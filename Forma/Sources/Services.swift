import Foundation
import Security
import UIKit
import Vision

// MARK: - Keychain

/// Секрети (API-ключ) — у Keychain. Якщо Keychain недоступний (буває в деяких підписаних «збоку» збірках),
/// ключ лишається в UserDefaults цього застосунку.
enum SecureStore {
    private static let service = "com.forma.app"

    static func set(_ value: String, for key: String) {
        delete(key)
        guard !value.isEmpty else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        if status != errSecSuccess {
            UserDefaults.standard.set(value, forKey: "fallback_" + key)
        }
    }

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
           let data = item as? Data,
           let value = String(data: data, encoding: .utf8) {
            return value
        }
        return UserDefaults.standard.string(forKey: "fallback_" + key)
    }

    static func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
        UserDefaults.standard.removeObject(forKey: "fallback_" + key)
    }
}

// MARK: - Open Food Facts (відкрита база продуктів зі штрихкодами)

@MainActor
enum OpenFoodFacts {
    private static let fields = "code,product_name,product_name_uk,product_name_ru,product_name_en,brands,nutriments,serving_quantity"
    private static let userAgent = "Forma/1.0 (iOS; personal nutrition diary)"

    static func product(barcode: String) async throws -> FoodItem? {
        guard var components = URLComponents(string: "https://world.openfoodfacts.org/api/v2/product/\(barcode).json") else { return nil }
        components.queryItems = [URLQueryItem(name: "fields", value: fields)]
        guard let url = components.url else { return nil }
        let json = try await get(url)
        guard let product = json["product"] as? [String: Any] else { return nil }
        return parse(product, fallbackCode: barcode)
    }

    static func search(_ query: String) async throws -> [FoodItem] {
        guard var components = URLComponents(string: "https://world.openfoodfacts.org/cgi/search.pl") else { return [] }
        components.queryItems = [
            URLQueryItem(name: "search_terms", value: query),
            URLQueryItem(name: "search_simple", value: "1"),
            URLQueryItem(name: "action", value: "process"),
            URLQueryItem(name: "json", value: "1"),
            URLQueryItem(name: "page_size", value: "30"),
            URLQueryItem(name: "fields", value: fields)
        ]
        guard let url = components.url else { return [] }
        let json = try await get(url)
        let products = json["products"] as? [[String: Any]] ?? []
        return products.compactMap { parse($0, fallbackCode: nil) }
    }

    private static func get(_ url: URL) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: request)
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private static func number(_ any: Any?) -> Double? {
        if let value = any as? Double { return value }
        if let value = any as? Int { return Double(value) }
        if let value = any as? String { return Double(value.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }

    private static func parse(_ product: [String: Any], fallbackCode: String?) -> FoodItem? {
        let candidates: [Any?] = [product["product_name_uk"], product["product_name"], product["product_name_ru"], product["product_name_en"]]
        let names = candidates.compactMap { ($0 as? String)?.trimmed }.filter { !$0.isEmpty }
        guard let name = names.first else { return nil }

        let n = product["nutriments"] as? [String: Any] ?? [:]
        var kcal = number(n["energy-kcal_100g"])
        if kcal == nil, let kj = number(n["energy_100g"]) { kcal = kj / 4.184 }
        guard let kcal else { return nil }

        let nutrients = Nutrients(kcal: kcal,
                                  protein: number(n["proteins_100g"]) ?? 0,
                                  fat: number(n["fat_100g"]) ?? 0,
                                  carbs: number(n["carbohydrates_100g"]) ?? 0)
        let brand = (product["brands"] as? String)?
            .split(separator: ",").first
            .map { String($0).trimmed }
        let serving = number(product["serving_quantity"])
        let code = (product["code"] as? String) ?? fallbackCode
        return FoodItem(name: name,
                        brand: (brand?.isEmpty ?? true) ? nil : brand,
                        per100: nutrients,
                        servingGrams: (serving ?? 0) > 0 ? serving : nil,
                        barcode: code,
                        source: .openFoodFacts)
    }
}

// MARK: - Фото

enum ImageTools {
    /// Зменшує фото (довша сторона ≤ maxSide) і «вирівнює» орієнтацію.
    static func prepare(_ image: UIImage, maxSide: CGFloat = 1568) -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    static func jpeg(_ image: UIImage, maxSide: CGFloat = 1568, quality: CGFloat = 0.8) -> Data? {
        prepare(image, maxSide: maxSide).jpegData(compressionQuality: quality)
    }

    /// Шукає на фото штрихкод EAN/UPC (локально, без інтернету).
    static func detectBarcode(in image: UIImage) async -> String? {
        guard let cgImage = image.cgImage else { return nil }
        return await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNDetectBarcodesRequest()
                request.symbologies = [.ean13, .ean8, .upce, .code128]
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                } catch {
                    continuation.resume(returning: nil)
                    return
                }
                let payloads = (request.results ?? []).compactMap { $0.payloadStringValue }
                let code = payloads.first { $0.count >= 8 && $0.allSatisfy { $0.isNumber } }
                continuation.resume(returning: code)
            }
        }
    }
}
