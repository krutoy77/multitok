import Foundation
import SwiftUI

// MARK: - Мітки змін для злиття

/// Коли кожен запис востаннє змінювався чи видалявся на цьому пристрої (ключі «вид:id»).
struct SyncMeta: Codable, Equatable {
    var stamps: [String: Date] = [:]
    var tombstones: [String: Date] = [:]
}

/// Те, що лежить на сервері: дані + мітки змін.
struct SyncPayload: Codable, Equatable {
    var data: AppData
    var stamps: [String: Date]
    var tombstones: [String: Date]
}

enum SyncEngine {
    private static func key<T: Identifiable>(_ kind: String, _ item: T) -> String where T.ID: CustomStringConvertible {
        "\(kind):\(item.id.description)"
    }

    /// Порівнює дві версії списку й оновлює мітки: змінені/нові — «зараз», зниклі — у видалені.
    static func stamp<T: Identifiable & Equatable>(_ old: [T], _ new: [T], kind: String, now: Date, meta: inout SyncMeta) where T.ID: CustomStringConvertible {
        var oldMap: [String: T] = [:]
        for item in old { oldMap[key(kind, item)] = item }
        var seen = Set<String>()
        for item in new {
            let k = key(kind, item)
            seen.insert(k)
            if oldMap[k] != item {
                meta.stamps[k] = now
                meta.tombstones[k] = nil
            }
        }
        for k in oldMap.keys where !seen.contains(k) {
            meta.tombstones[k] = now
            meta.stamps[k] = nil
        }
    }

    private static func mergeList<T: Identifiable>(_ local: [T], _ remote: [T], kind: String,
                                                    localStamps: [String: Date], remoteStamps: [String: Date],
                                                    tombstones: [String: Date]) -> [T] where T.ID: CustomStringConvertible {
        var result: [T] = []
        var index: [String: Int] = [:]
        for item in local {
            let k = key(kind, item)
            if let deleted = tombstones[k], deleted >= (localStamps[k] ?? .distantPast) { continue }
            index[k] = result.count
            result.append(item)
        }
        for item in remote {
            let k = key(kind, item)
            if let deleted = tombstones[k], deleted >= (remoteStamps[k] ?? .distantPast) { continue }
            if let i = index[k] {
                if (remoteStamps[k] ?? .distantPast) > (localStamps[k] ?? .distantPast) {
                    result[i] = item
                }
            } else {
                index[k] = result.count
                result.append(item)
            }
        }
        return result
    }

    private static func pick<T>(_ key: String, _ local: T, _ remote: T, _ ls: [String: Date], _ rs: [String: Date]) -> T {
        (rs[key] ?? .distantPast) > (ls[key] ?? .distantPast) ? remote : local
    }

    static func merge(local: SyncPayload, remote: SyncPayload) -> SyncPayload {
        let ls = local.stamps
        let rs = remote.stamps
        var stamps = ls.merging(rs) { max($0, $1) }
        var tombstones = local.tombstones.merging(remote.tombstones) { max($0, $1) }

        var data = AppData()
        data.diary = mergeList(local.data.diary, remote.data.diary, kind: "diary", localStamps: ls, remoteStamps: rs, tombstones: tombstones)
        data.customFoods = mergeList(local.data.customFoods, remote.data.customFoods, kind: "food", localStamps: ls, remoteStamps: rs, tombstones: tombstones)
        data.weights = mergeList(local.data.weights, remote.data.weights, kind: "weight", localStamps: ls, remoteStamps: rs, tombstones: tombstones)
        data.customExercises = mergeList(local.data.customExercises, remote.data.customExercises, kind: "exercise", localStamps: ls, remoteStamps: rs, tombstones: tombstones)
        data.programs = mergeList(local.data.programs, remote.data.programs, kind: "program", localStamps: ls, remoteStamps: rs, tombstones: tombstones)
        data.sessions = mergeList(local.data.sessions, remote.data.sessions, kind: "session", localStamps: ls, remoteStamps: rs, tombstones: tombstones)
        data.profile = pick("profile", local.data.profile, remote.data.profile, ls, rs)
        data.activeProgramId = pick("activeProgram", local.data.activeProgramId, remote.data.activeProgramId, ls, rs)
        data.activeSessionId = pick("activeSession", local.data.activeSessionId, remote.data.activeSessionId, ls, rs)

        // Одна вага на день: лишаємо найсвіжіший запис.
        var byDay: [String: WeightEntry] = [:]
        for entry in data.weights {
            let k = "weight:\(entry.id.uuidString)"
            if let existing = byDay[entry.day] {
                let existingStamp = stamps["weight:\(existing.id.uuidString)"] ?? .distantPast
                if (stamps[k] ?? .distantPast) > existingStamp { byDay[entry.day] = entry }
            } else {
                byDay[entry.day] = entry
            }
        }
        data.weights = byDay.values.sorted { $0.day < $1.day }

        // Прибираємо зайві мітки: запис, змінений після видалення, «воскресає»; старі видалення забуваємо.
        let horizon = Date().addingTimeInterval(-120 * 24 * 3600)
        for (k, deleted) in tombstones {
            if let changed = stamps[k], changed > deleted {
                tombstones[k] = nil
            } else {
                stamps[k] = nil
                if deleted < horizon { tombstones[k] = nil }
            }
        }
        return SyncPayload(data: data, stamps: stamps, tombstones: tombstones)
    }
}

// MARK: - Supabase: вхід і синхронізація

@MainActor
final class SyncService: ObservableObject {
    enum Status: Equatable {
        case idle
        case syncing
        case done(Date)
        case failed(String)
    }

    @Published var status: Status = .idle
    @Published private(set) var email: String?
    @Published private(set) var serverURL: String
    @Published private(set) var serverKey: String

    var isConfigured: Bool { !serverURL.isEmpty && !serverKey.isEmpty }
    var isSignedIn: Bool { userId != nil && SecureStore.get(refreshKey) != nil }

    private unowned let store: AppStore
    private var userId: String?
    private var syncTask: Task<Void, Never>?
    private var isSyncing = false

    private let refreshKey = "supabase_refresh_token"
    private let accessKey = "supabase_access_token"
    private let defaults = UserDefaults.standard

    init(store: AppStore) {
        self.store = store
        serverURL = UserDefaults.standard.string(forKey: "sync_url") ?? ""
        serverKey = UserDefaults.standard.string(forKey: "sync_key") ?? ""
        userId = UserDefaults.standard.string(forKey: "sync_user_id")
        email = UserDefaults.standard.string(forKey: "sync_email")
        if let last = UserDefaults.standard.object(forKey: "sync_last") as? Date {
            status = .done(last)
        }
        store.onLocalChange = { [weak self] in self?.scheduleSync() }
    }

    // MARK: Налаштування сервера

    func configure(url: String, key: String) {
        var cleaned = url.trimmed
        while cleaned.hasSuffix("/") { cleaned.removeLast() }
        if !cleaned.isEmpty && !cleaned.hasPrefix("http") { cleaned = "https://" + cleaned }
        serverURL = cleaned
        serverKey = key.trimmed
        defaults.set(serverURL, forKey: "sync_url")
        defaults.set(serverKey, forKey: "sync_key")
    }

    func resetServer() {
        signOut()
        configure(url: "", key: "")
    }

    // MARK: Вхід / реєстрація

    /// Повертає true, якщо вхід виконано одразу; false — якщо треба підтвердити пошту.
    func signUp(email: String, password: String) async throws -> Bool {
        let json = try await authCall("auth/v1/signup", body: ["email": email.trimmed, "password": password])
        if json["access_token"] != nil {
            try saveSession(json)
            await syncNow()
            return true
        }
        return false
    }

    func signIn(email: String, password: String) async throws {
        let json = try await authCall("auth/v1/token?grant_type=password", body: ["email": email.trimmed, "password": password])
        try saveSession(json)
        await syncNow()
    }

    func signOut() {
        syncTask?.cancel()
        SecureStore.delete(refreshKey)
        SecureStore.delete(accessKey)
        defaults.removeObject(forKey: "sync_user_id")
        defaults.removeObject(forKey: "sync_email")
        defaults.removeObject(forKey: "sync_expires")
        defaults.removeObject(forKey: "sync_last")
        userId = nil
        email = nil
        status = .idle
    }

    private func saveSession(_ json: [String: Any]) throws {
        guard let access = json["access_token"] as? String,
              let refresh = json["refresh_token"] as? String else {
            throw AIError("Сервер не повернув сесію входу.")
        }
        let user = json["user"] as? [String: Any]
        let expiresIn = (json["expires_in"] as? Double) ?? Double(json["expires_in"] as? Int ?? 3600)
        SecureStore.set(access, for: accessKey)
        SecureStore.set(refresh, for: refreshKey)
        defaults.set(Date().addingTimeInterval(expiresIn - 60), forKey: "sync_expires")
        if let id = user?["id"] as? String {
            userId = id
            defaults.set(id, forKey: "sync_user_id")
        }
        if let mail = user?["email"] as? String {
            email = mail
            defaults.set(mail, forKey: "sync_email")
        }
    }

    private func validAccessToken() async throws -> String {
        if let token = SecureStore.get(accessKey),
           let expires = defaults.object(forKey: "sync_expires") as? Date,
           expires > Date() {
            return token
        }
        guard let refresh = SecureStore.get(refreshKey) else {
            throw AIError("Увійдіть в акаунт ще раз.")
        }
        do {
            let json = try await authCall("auth/v1/token?grant_type=refresh_token", body: ["refresh_token": refresh])
            try saveSession(json)
        } catch let error as SyncHTTPError where error.status == 400 || error.status == 401 {
            signOut()
            throw AIError("Сесія завершилась — увійдіть в акаунт ще раз.")
        }
        guard let token = SecureStore.get(accessKey) else { throw AIError("Увійдіть в акаунт ще раз.") }
        return token
    }

    // MARK: Синхронізація

    func scheduleSync() {
        guard isSignedIn else { return }
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    func syncNow() async {
        guard isConfigured, isSignedIn, !isSyncing else { return }
        isSyncing = true
        status = .syncing
        defer { isSyncing = false }
        do {
            for _ in 0..<3 {
                let token = try await validAccessToken()
                let remote = try await fetchRemote(token: token)
                store.saveNow()
                let local = store.syncPayload()
                let merged = remote.payload.map { SyncEngine.merge(local: local, remote: $0) } ?? local
                store.applySynced(merged)
                if let payload = remote.payload, payload == merged {
                    finish()
                    return
                }
                let pushed: Bool
                if let version = remote.version {
                    pushed = try await update(merged, expectedVersion: version, token: token)
                } else {
                    pushed = try await insert(merged, token: token)
                }
                if pushed {
                    finish()
                    return
                }
            }
            status = .failed("Інший пристрій саме синхронізується. Спробуйте за хвилину.")
        } catch is CancellationError {
            status = .idle
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private func finish() {
        let now = Date()
        defaults.set(now, forKey: "sync_last")
        status = .done(now)
    }

    // MARK: HTTP

    struct SyncHTTPError: LocalizedError {
        let status: Int
        let message: String
        var errorDescription: String? { message }
    }

    private func url(_ path: String) throws -> URL {
        guard isConfigured, let url = URL(string: serverURL + "/" + path) else {
            throw AIError("Спершу вкажіть адресу й ключ сервера синхронізації.")
        }
        return url
    }

    private func send(_ request: URLRequest) async throws -> (Data, Int) {
        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: request)
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw AIError("Немає з'єднання із сервером синхронізації.")
        }
        let status = (result.1 as? HTTPURLResponse)?.statusCode ?? 0
        return (result.0, status)
    }

    private static func errorMessage(_ data: Data, status: Int) -> String {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let raw = (json["msg"] as? String) ?? (json["error_description"] as? String)
            ?? (json["message"] as? String) ?? (json["error"] as? String) ?? String(data: data, encoding: .utf8) ?? ""
        let lower = raw.lowercased()
        if lower.contains("invalid login credentials") { return "Невірна пошта або пароль." }
        if lower.contains("email not confirmed") { return "Пошту ще не підтверджено — перевірте лист від Supabase." }
        if lower.contains("already registered") || lower.contains("already exists") { return "Такий акаунт уже є — увійдіть." }
        if lower.contains("password should be") || lower.contains("weak") { return "Занадто простий пароль (мінімум 6 символів)." }
        if lower.contains("does not exist") || lower.contains("forma_sync") {
            return "На сервері немає таблиці forma_sync. Виконайте SQL з інструкції в Supabase → SQL Editor."
        }
        if status == 401 || lower.contains("invalid api key") { return "Невірний ключ сервера (anon / publishable key)." }
        return "Помилка сервера (\(status)): \(raw)"
    }

    private func authCall(_ path: String, body: [String: Any]) async throws -> [String: Any] {
        var request = URLRequest(url: try url(path))
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(serverKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, status) = try await send(request)
        guard (200..<300).contains(status) else {
            throw SyncHTTPError(status: status, message: SyncService.errorMessage(data, status: status))
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private func restRequest(_ path: String, method: String, token: String, body: Any? = nil, prefer: String? = nil) throws -> URLRequest {
        var request = URLRequest(url: try url(path))
        request.httpMethod = method
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(serverKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let prefer { request.setValue(prefer, forHTTPHeaderField: "Prefer") }
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        return request
    }

    private static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    private func fetchRemote(token: String) async throws -> (payload: SyncPayload?, version: Int?) {
        guard let uid = userId else { throw AIError("Увійдіть в акаунт ще раз.") }
        let request = try restRequest("rest/v1/forma_sync?select=data,version&user_id=eq.\(uid)", method: "GET", token: token)
        let (data, status) = try await send(request)
        guard (200..<300).contains(status) else {
            throw SyncHTTPError(status: status, message: SyncService.errorMessage(data, status: status))
        }
        let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
        guard let row = rows.first else { return (nil, nil) }
        let version = (row["version"] as? Int) ?? Int(row["version"] as? Double ?? 0)
        guard let object = row["data"], JSONSerialization.isValidJSONObject(object),
              let raw = try? JSONSerialization.data(withJSONObject: object),
              let payload = try? SyncService.decoder().decode(SyncPayload.self, from: raw) else {
            return (nil, version)
        }
        return (payload, version)
    }

    private func payloadObject(_ payload: SyncPayload) throws -> Any {
        let raw = try SyncService.encoder().encode(payload)
        return try JSONSerialization.jsonObject(with: raw)
    }

    private func insert(_ payload: SyncPayload, token: String) async throws -> Bool {
        guard let uid = userId else { throw AIError("Увійдіть в акаунт ще раз.") }
        let body: [String: Any] = ["user_id": uid, "data": try payloadObject(payload), "version": 1]
        let request = try restRequest("rest/v1/forma_sync", method: "POST", token: token, body: body, prefer: "return=minimal")
        let (data, status) = try await send(request)
        if status == 409 { return false }
        guard (200..<300).contains(status) else {
            throw SyncHTTPError(status: status, message: SyncService.errorMessage(data, status: status))
        }
        return true
    }

    private func update(_ payload: SyncPayload, expectedVersion: Int, token: String) async throws -> Bool {
        guard let uid = userId else { throw AIError("Увійдіть в акаунт ще раз.") }
        let body: [String: Any] = ["data": try payloadObject(payload), "version": expectedVersion + 1]
        let path = "rest/v1/forma_sync?user_id=eq.\(uid)&version=eq.\(expectedVersion)"
        let request = try restRequest(path, method: "PATCH", token: token, body: body, prefer: "return=representation")
        let (data, status) = try await send(request)
        guard (200..<300).contains(status) else {
            throw SyncHTTPError(status: status, message: SyncService.errorMessage(data, status: status))
        }
        let rows = (try? JSONSerialization.jsonObject(with: data)) as? [Any] ?? []
        return !rows.isEmpty
    }

    // MARK: Інструкція

    static let setupSQL = """
    create table if not exists public.forma_sync (
      user_id uuid primary key references auth.users (id) on delete cascade,
      data jsonb not null,
      version bigint not null default 1,
      updated_at timestamptz not null default now()
    );
    alter table public.forma_sync enable row level security;
    grant select, insert, update, delete on public.forma_sync to authenticated;
    create policy "forma own select" on public.forma_sync for select to authenticated using ((select auth.uid()) = user_id);
    create policy "forma own insert" on public.forma_sync for insert to authenticated with check ((select auth.uid()) = user_id);
    create policy "forma own update" on public.forma_sync for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
    create policy "forma own delete" on public.forma_sync for delete to authenticated using ((select auth.uid()) = user_id);
    """
}
