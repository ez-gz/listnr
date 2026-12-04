import Foundation
import SQLite3

enum StoreError: LocalizedError {
    case database(String)

    var errorDescription: String? {
        switch self {
        case .database(let message): return "Local history could not be saved: \(message)"
        }
    }
}

final class LocalStore {
    private var database: OpaquePointer?
    private let rootURL: URL

    init(rootURL customRootURL: URL? = nil, fileManager: FileManager = .default) throws {
        if let customRootURL {
            rootURL = customRootURL
        } else {
            let applicationSupport = try fileManager.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            rootURL = applicationSupport.appendingPathComponent("MicCheck", isDirectory: true)
        }
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let databaseURL = rootURL.appendingPathComponent("miccheck.sqlite")

        guard sqlite3_open(databaseURL.path, &database) == SQLITE_OK else {
            throw StoreError.database(errorMessage)
        }
        try execute("""
            CREATE TABLE IF NOT EXISTS comparisons (
                id TEXT PRIMARY KEY,
                created_at REAL NOT NULL
            );
            """)
        try execute("""
            CREATE TABLE IF NOT EXISTS samples (
                id TEXT PRIMARY KEY,
                comparison_id TEXT NOT NULL,
                device_uid TEXT NOT NULL,
                device_name TEXT NOT NULL,
                file_path TEXT NOT NULL,
                score INTEGER NOT NULL,
                measurements_json BLOB NOT NULL,
                FOREIGN KEY(comparison_id) REFERENCES comparisons(id)
            );
            """)
        try execute("""
            CREATE TABLE IF NOT EXISTS recordings (
                id TEXT PRIMARY KEY,
                device_uid TEXT NOT NULL,
                device_name TEXT NOT NULL,
                file_path TEXT NOT NULL,
                environment TEXT NOT NULL,
                created_at REAL NOT NULL,
                score INTEGER NOT NULL,
                measurements_json BLOB NOT NULL,
                manual_rank INTEGER,
                global_rank INTEGER
            );
            """)
        try addColumnIfNeeded(
            table: "recordings",
            column: "global_rank",
            definition: "INTEGER"
        )
    }

    deinit {
        sqlite3_close(database)
    }

    func recordingURL(sampleID: UUID, microphone: Microphone) throws -> URL {
        let directory = rootURL
            .appendingPathComponent("Recordings", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let safeName = microphone.name
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let filename = "\(sampleID.uuidString)-\(safeName.isEmpty ? "microphone" : safeName).caf"
        return directory.appendingPathComponent(filename)
    }

    func save(_ sample: MicrophoneSample) throws {
        let encoder = JSONEncoder()
        let data = try encoder.encode(sample.measurements)
        try execute("""
            INSERT OR REPLACE INTO recordings
            (id, device_uid, device_name, file_path, environment, created_at, score, measurements_json, manual_rank, global_rank)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """) { statement in
                self.bind(sample.id.uuidString, to: statement, at: 1)
                self.bind(sample.microphoneID, to: statement, at: 2)
                self.bind(sample.microphoneName, to: statement, at: 3)
                self.bind(sample.recordingURL.path, to: statement, at: 4)
                self.bind(sample.environment, to: statement, at: 5)
                sqlite3_bind_double(statement, 6, sample.createdAt.timeIntervalSince1970)
                sqlite3_bind_int(statement, 7, Int32(sample.measurements.score))
                _ = data.withUnsafeBytes { bytes in
                    sqlite3_bind_blob(statement, 8, bytes.baseAddress, Int32(data.count), self.transientDestructor)
                }
                if let manualRank = sample.manualRank {
                    sqlite3_bind_int(statement, 9, Int32(manualRank))
                } else {
                    sqlite3_bind_null(statement, 9)
                }
                if let globalRank = sample.globalRank {
                    sqlite3_bind_int(statement, 10, Int32(globalRank))
                } else {
                    sqlite3_bind_null(statement, 10)
                }
            }
    }

    func loadSamples() throws -> [MicrophoneSample] {
        var statement: OpaquePointer?
        let sql = """
            SELECT id, device_uid, device_name, file_path, environment, created_at, measurements_json, manual_rank, global_rank
            FROM recordings
            ORDER BY created_at DESC;
            """
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StoreError.database(errorMessage)
        }
        defer { sqlite3_finalize(statement) }

        let decoder = JSONDecoder()
        var samples: [MicrophoneSample] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard
                let idText = text(from: statement, at: 0),
                let id = UUID(uuidString: idText),
                let microphoneID = text(from: statement, at: 1),
                let microphoneName = text(from: statement, at: 2),
                let filePath = text(from: statement, at: 3),
                let environment = text(from: statement, at: 4),
                let blob = sqlite3_column_blob(statement, 6)
            else { continue }

            let data = Data(bytes: blob, count: Int(sqlite3_column_bytes(statement, 6)))
            guard let measurements = try? decoder.decode(AudioMeasurements.self, from: data) else { continue }
            let manualRank = sqlite3_column_type(statement, 7) == SQLITE_NULL
                ? nil
                : Int(sqlite3_column_int(statement, 7))
            let globalRank = sqlite3_column_type(statement, 8) == SQLITE_NULL
                ? nil
                : Int(sqlite3_column_int(statement, 8))
            samples.append(MicrophoneSample(
                id: id,
                microphoneID: microphoneID,
                microphoneName: microphoneName,
                recordingURL: URL(fileURLWithPath: filePath),
                environment: environment,
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 5)),
                measurements: measurements,
                manualRank: manualRank,
                globalRank: globalRank
            ))
        }
        return samples
    }

    func delete(sampleID: UUID) throws {
        try execute("DELETE FROM recordings WHERE id = ?;") { statement in
            self.bind(sampleID.uuidString, to: statement, at: 1)
        }
    }

    func migrateLocationPresets(_ samples: [MicrophoneSample]) throws {
        let changed = samples.filter {
            $0.environment != LocationPreset.migrated(from: $0.environment).rawValue
        }
        guard !changed.isEmpty else { return }
        try execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            for sample in changed {
                try execute("UPDATE recordings SET environment = ? WHERE id = ?;") { statement in
                    self.bind(LocationPreset.migrated(from: sample.environment).rawValue, to: statement, at: 1)
                    self.bind(sample.id.uuidString, to: statement, at: 2)
                }
            }
            try execute("COMMIT;")
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    func updateEnvironment(sampleID: UUID, environment: String) throws {
        try execute("UPDATE recordings SET environment = ?, manual_rank = NULL WHERE id = ?;") { statement in
            self.bind(environment, to: statement, at: 1)
            self.bind(sampleID.uuidString, to: statement, at: 2)
        }
    }

    func saveEnvironmentOrder(sampleIDs: [UUID]) throws {
        try saveOrder(sampleIDs: sampleIDs, column: "manual_rank")
    }

    func saveGlobalOrder(sampleIDs: [UUID]) throws {
        try saveOrder(sampleIDs: sampleIDs, column: "global_rank")
    }

    private func saveOrder(sampleIDs: [UUID], column: String) throws {
        try execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            for (rank, sampleID) in sampleIDs.enumerated() {
                try execute("UPDATE recordings SET \(column) = ? WHERE id = ?;") { statement in
                    sqlite3_bind_int(statement, 1, Int32(rank))
                    self.bind(sampleID.uuidString, to: statement, at: 2)
                }
            }
            try execute("COMMIT;")
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    private func addColumnIfNeeded(table: String, column: String, definition: String) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "PRAGMA table_info(\(table));", -1, &statement, nil) == SQLITE_OK else {
            throw StoreError.database(errorMessage)
        }
        defer { sqlite3_finalize(statement) }

        var columns: Set<String> = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let name = text(from: statement, at: 1) {
                columns.insert(name)
            }
        }
        if !columns.contains(column) {
            try execute("ALTER TABLE \(table) ADD COLUMN \(column) \(definition);")
        }
    }

    private var transientDestructor: sqlite3_destructor_type {
        unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    }

    private func bind(_ value: String, to statement: OpaquePointer?, at index: Int32) {
        sqlite3_bind_text(statement, index, value, -1, transientDestructor)
    }

    private func text(from statement: OpaquePointer?, at index: Int32) -> String? {
        guard let value = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: value)
    }

    private func execute(_ sql: String, bindings: ((OpaquePointer?) -> Void)? = nil) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StoreError.database(errorMessage)
        }
        defer { sqlite3_finalize(statement) }
        bindings?(statement)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StoreError.database(errorMessage)
        }
    }

    private var errorMessage: String {
        guard let database, let message = sqlite3_errmsg(database) else { return "Unknown SQLite error" }
        return String(cString: message)
    }
}
