import CryptoKit
import Foundation

typealias JSON = [String: Any]

struct ReleaseError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

extension Dictionary where Key == String, Value == Any {
    var list: [JSON] { self["data"] as? [JSON] ?? [] }
    var one: JSON { self["data"] as? JSON ?? [:] }
    var id: String { self["id"] as? String ?? "" }
    var attributes: JSON { self["attributes"] as? JSON ?? [:] }

    func text(_ name: String) -> String { attributes[name] as? String ?? "" }

    func relatedID(_ name: String) -> String? {
        let relationships = self["relationships"] as? JSON
        return (relationships?[name] as? JSON)?.one["id"] as? String
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString()
            .replacing("+", with: "-")
            .replacing("/", with: "_")
            .replacing("=", with: "")
    }
}

struct AppStoreConnect {
    let keyID: String
    let issuerID: String
    let privateKey: P256.Signing.PrivateKey

    init() throws {
        keyID = try setting("ASC_KEY_ID")
        issuerID = try setting("ASC_ISSUER_ID")
        let keyBody = try setting("ASC_PRIVATE_KEY")
            .replacing(#/-----[^-]+-----|\\n|\s/#, with: "")
        guard let der = Data(base64Encoded: keyBody) else {
            throw ReleaseError("ASC_PRIVATE_KEY is not the text of a .p8 file.")
        }
        privateKey = try P256.Signing.PrivateKey(derRepresentation: der)
    }

    private func token() throws -> String {
        let now = Int(Date.now.timeIntervalSince1970)
        let header: JSON = ["alg": "ES256", "kid": keyID, "typ": "JWT"]
        let claims: JSON = ["iss": issuerID, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"]
        let content = try [header, claims]
            .map { try JSONSerialization.data(withJSONObject: $0).base64URL }
            .joined(separator: ".")
        let signature = try privateKey.signature(for: Data(content.utf8))
        return content + "." + signature.rawRepresentation.base64URL
    }

    @discardableResult
    func send(_ method: String, _ path: String, query: [String: String] = [:], data: JSON? = nil) async throws -> JSON {
        var url = URL(string: "https://api.appstoreconnect.apple.com/v1/\(path)")!
        url.append(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) })
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(try token())", forHTTPHeaderField: "Authorization")
        if let data {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: ["data": data])
        }
        let (body, response) = try await URLSession.shared.data(for: request)
        let status = (response as! HTTPURLResponse).statusCode
        guard 200..<300 ~= status else {
            throw ReleaseError("\(method) \(path) failed with \(status): \(String(decoding: body, as: UTF8.self))")
        }
        return body.isEmpty ? [:] : try JSONSerialization.jsonObject(with: body) as? JSON ?? [:]
    }
}

func setting(_ name: String) throws -> String {
    guard let value = ProcessInfo.processInfo.environment[name], !value.isEmpty else {
        throw ReleaseError("\(name) is not set.")
    }
    return value
}

let editableStates = ["PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"]
let statesBeforeApproval = editableStates + [
    "READY_FOR_REVIEW", "WAITING_FOR_REVIEW", "IN_REVIEW", "WAITING_FOR_EXPORT_COMPLIANCE",
]

struct VersionNumber: Comparable, CustomStringConvertible {
    let parts: [Int]

    init(_ text: some StringProtocol) { parts = text.split(separator: ".").map { Int($0) ?? 0 } }

    var description: String { parts.map(String.init).joined(separator: ".") }
    var subsequent: String { "\(parts.first ?? 1).\(parts.dropFirst().first.map { $0 + 1 } ?? 1)" }

    static func < (left: VersionNumber, right: VersionNumber) -> Bool {
        left.parts.lexicographicallyPrecedes(right.parts)
    }
}

func related(_ type: String, _ id: String) -> JSON {
    ["data": ["type": type, "id": id]]
}

func uploadedBuild(of commit: String, product: String, api: AppStoreConnect) async throws -> JSON {
    let releaseWorkflow = try setting("CI_WORKFLOW_ID")
    let deadline = ContinuousClock.now + .seconds(45 * 60)
    while ContinuousClock.now < deadline {
        let runs = try await api.send(
            "GET", "ciProducts/\(product)/buildRuns",
            query: ["sort": "-number", "limit": "50", "include": "workflow"]
        ).list.filter { run in
            (run.attributes["sourceCommit"] as? JSON)?["commitSha"] as? String == commit
                && run.relatedID("workflow")?.lowercased() != releaseWorkflow.lowercased()
        }
        let usableRuns = runs.filter { ["", "SUCCEEDED"].contains($0.text("completionStatus")) }
        guard !usableRuns.isEmpty else {
            throw ReleaseError("Commit \(commit) has no usable build. Build main at this commit, then rebuild this tag.")
        }
        for run in usableRuns where run.text("completionStatus") == "SUCCEEDED" {
            let builds = try await api.send("GET", "ciBuildRuns/\(run.id)/builds").list
            if let build = builds.first(where: { $0.text("processingState") == "VALID" }) {
                return build
            }
            if let build = builds.first(where: { $0.text("processingState") != "PROCESSING" }) {
                throw ReleaseError("Apple did not accept build \(build.text("version")).")
            }
        }
        print("Waiting for the TestFlight build of \(commit).")
        try await Task.sleep(for: .seconds(30))
    }
    throw ReleaseError("The TestFlight build of \(commit) was not ready in 45 minutes.")
}

func versionToSubmit(_ number: String, among versions: [JSON], app: String, api: AppStoreConnect) async throws -> JSON {
    guard let version = versions.first(where: { $0.text("versionString") == number }) else {
        return try await api.send("POST", "appStoreVersions", data: [
            "type": "appStoreVersions",
            "attributes": ["platform": "IOS", "versionString": number, "releaseType": "AFTER_APPROVAL"],
            "relationships": ["app": related("apps", app)],
        ]).one
    }
    guard editableStates.contains(version.text("appVersionState")) else {
        throw ReleaseError("Version \(number) is \(version.text("appVersionState")). Set a new version number.")
    }
    return version
}

/// The App Store uses codes such as "es-ES" and "es-MX". One file has the text for all regions of a language.
func whatsNew(_ number: String, locale: String) throws -> String {
    let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "WhatsNew")
    let language = locale.split(separator: "-").first.map(String.init) ?? locale
    let files = [locale, language, "en"].map { folder.appending(path: "\($0).txt") }
    guard let file = files.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
        throw ReleaseError("WhatsNew/en.txt is missing.")
    }
    let parts = try String(contentsOf: file, encoding: .utf8).split(separator: "\n", maxSplits: 1)
    guard parts.count == 2, parts[0] == number else {
        throw ReleaseError("The first line of \(file.lastPathComponent) must be \(number), with the text below it.")
    }
    return parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
}

func setWhatsNew(_ number: String, version: String, api: AppStoreConnect) async throws {
    let localizations = try await api.send("GET", "appStoreVersions/\(version)/appStoreVersionLocalizations").list
    for localization in localizations {
        try await api.send("PATCH", "appStoreVersionLocalizations/\(localization.id)", data: [
            "type": "appStoreVersionLocalizations",
            "id": localization.id,
            "attributes": ["whatsNew": try whatsNew(number, locale: localization.text("locale"))],
        ])
    }
}

func submit(version: String, app: String, api: AppStoreConnect) async throws {
    let drafts = try await api.send("GET", "reviewSubmissions", query: [
        "filter[app]": app,
        "filter[platform]": "IOS",
        "filter[state]": "READY_FOR_REVIEW",
        "include": "appStoreVersionForReview",
    ]).list
    let submission: JSON
    if let draft = drafts.first {
        submission = draft
    } else {
        submission = try await api.send("POST", "reviewSubmissions", data: [
            "type": "reviewSubmissions",
            "attributes": ["platform": "IOS"],
            "relationships": ["app": related("apps", app)],
        ]).one
    }
    if submission.relatedID("appStoreVersionForReview") != version {
        try await api.send("POST", "reviewSubmissionItems", data: [
            "type": "reviewSubmissionItems",
            "relationships": [
                "reviewSubmission": related("reviewSubmissions", submission.id),
                "appStoreVersion": related("appStoreVersions", version),
            ],
        ])
    }
    try await api.send("PATCH", "reviewSubmissions/\(submission.id)", data: [
        "type": "reviewSubmissions",
        "id": submission.id,
        "attributes": ["submitted": true],
    ])
}

func release() async throws {
    let api = try AppStoreConnect()
    let tag = try setting("CI_TAG")
    let product = try setting("CI_PRODUCT_ID")
    let app = try await api.send("GET", "ciProducts/\(product)/app").one.id

    let build = try await uploadedBuild(of: try setting("CI_COMMIT"), product: product, api: api)
    let number = try await api.send("GET", "builds/\(build.id)/preReleaseVersion").one.text("version")
    guard tag == "v\(number)" else {
        throw ReleaseError("The tag is \(tag), but the build has version \(number).")
    }

    let versions = try await api.send(
        "GET", "apps/\(app)/appStoreVersions", query: ["filter[platform]": "IOS", "limit": "200"]
    ).list
    let version = try await versionToSubmit(number, among: versions, app: app, api: api)
    try await api.send(
        "PATCH", "appStoreVersions/\(version.id)/relationships/build", data: ["type": "builds", "id": build.id]
    )

    let releasedStates = ["READY_FOR_DISTRIBUTION", "REPLACED_WITH_NEW_VERSION"]
    if versions.contains(where: { releasedStates.contains($0.text("appVersionState")) }) {
        try await setWhatsNew(number, version: version.id, api: api)
    }

    try await submit(version: version.id, app: app, api: api)
    print("Version \(number), build \(build.text("version")), is in App Review.")
}

/// Apple accepts no build with the number of an approved version, or with a lower number.
func setVersionAboveApprovedVersions() async throws {
    let api = try AppStoreConnect()
    let app = try await api.send("GET", "ciProducts/\(try setting("CI_PRODUCT_ID"))/app").one.id
    let approved = try await api.send(
        "GET", "apps/\(app)/appStoreVersions", query: ["filter[platform]": "IOS", "limit": "200"]
    ).list
        .filter { !statesBeforeApproval.contains($0.text("appVersionState")) }
        .map { VersionNumber($0.text("versionString")) }
        .max()

    let project = URL(filePath: try setting("CI_PRIMARY_REPOSITORY_PATH"))
        .appending(path: "Dolce.xcodeproj/project.pbxproj")
    var settings = try String(contentsOf: project, encoding: .utf8)
    let versionSetting = #/MARKETING_VERSION = ([0-9.]+);/#
    guard let current = settings.firstMatch(of: versionSetting).map({ VersionNumber($0.1) }) else {
        throw ReleaseError("The Xcode project has no MARKETING_VERSION.")
    }
    guard let approved, current <= approved else {
        print("Version \(current) is open for builds.")
        return
    }
    settings.replace(versionSetting, with: "MARKETING_VERSION = \(approved.subsequent);")
    try settings.write(to: project, atomically: true, encoding: .utf8)
    print("Apple approved version \(approved). This build has version \(approved.subsequent).")
}

do {
    if ProcessInfo.processInfo.environment["CI_TAG"] == nil {
        try await setVersionAboveApprovedVersions()
    } else {
        try await release()
    }
} catch {
    print("Release stopped: \(error)")
    exit(1)
}
