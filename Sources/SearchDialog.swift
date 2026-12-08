import AppKit

enum SearchDialog {
    static func ask(initial: SearchOptions = SearchOptions()) -> SearchOptions? {
        let alert = NSAlert(); alert.messageText = "Cerca nelle sottocartelle"
        alert.informativeText = "Cerca fino a 10.000 file. Le cartelle collegate e i pacchetti delle app non vengono attraversati."
        let name = NSTextField(string: initial.name)
        let extensions = NSTextField(string: initial.extensions.joined(separator: ", ")); extensions.placeholderString = "es. jpg, png, pdf"
        let minimum = NSTextField(string: initial.minBytes.map { String(Double($0) / 1_000_000) } ?? "")
        let maximum = NSTextField(string: initial.maxBytes.map { String(Double($0) / 1_000_000) } ?? "")
        minimum.placeholderString = "nessun minimo"; maximum.placeholderString = "nessun massimo"
        let after = NSDatePicker(); let before = NSDatePicker()
        for picker in [after, before] { picker.datePickerElements = [.yearMonthDay]; picker.datePickerStyle = .textFieldAndStepper }
        after.dateValue = initial.modifiedAfter ?? Calendar.current.date(byAdding: .month, value: -1, to: Date())!
        before.dateValue = initial.modifiedBefore.map { $0.addingTimeInterval(-1) } ?? Date()
        let useAfter = NSButton(checkboxWithTitle: "Modificato dal", target: nil, action: nil)
        let useBefore = NSButton(checkboxWithTitle: "Fino al", target: nil, action: nil)
        useAfter.state = initial.modifiedAfter == nil ? .off : .on; useBefore.state = initial.modifiedBefore == nil ? .off : .on
        let grid = NSGridView(views: [[NSTextField(labelWithString: "Nome contiene"), name], [NSTextField(labelWithString: "Estensioni"), extensions], [NSTextField(labelWithString: "Minimo (MB)"), minimum], [NSTextField(labelWithString: "Massimo (MB)"), maximum], [useAfter, after], [useBefore, before]])
        grid.rowSpacing = 10; grid.columnSpacing = 12; grid.frame = NSRect(x: 0, y: 0, width: 440, height: 205)
        grid.column(at: 1).width = 280
        alert.accessoryView = grid; alert.addButton(withTitle: "Cerca"); alert.addButton(withTitle: "Annulla")
        while alert.runModal() == .alertFirstButtonReturn {
            do {
                func bytes(_ field: NSTextField) throws -> Int64? {
                    let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    if value.isEmpty { return nil }
                    guard let number = Double(value.replacingOccurrences(of: ",", with: ".")), number.isFinite, number >= 0, number < Double(Int64.max) / 1_000_000 else { throw CocoaError(.formatting) }
                    return Int64(number * 1_000_000)
                }
                let min = try bytes(minimum), max = try bytes(maximum)
                guard min == nil || max == nil || min! <= max! else { throw CocoaError(.formatting) }
                let start = useAfter.state == .on ? Calendar.current.startOfDay(for: after.dateValue) : nil
                let end = useBefore.state == .on ? Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: before.dateValue)) : nil
                guard start == nil || end == nil || start! < end! else { throw CocoaError(.formatting) }
                let suffixes = extensions.stringValue.lowercased().split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace }).map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: ".")) }.filter { !$0.isEmpty }
                return SearchOptions(name: name.stringValue, extensions: suffixes, minBytes: min, maxBytes: max, modifiedAfter: start, modifiedBefore: end)
            } catch {
                let issue = NSAlert(); issue.messageText = "Controlla dimensioni e date."; issue.informativeText = "Usa dimensioni non negative, con minimo non superiore al massimo, e un intervallo di date valido."; issue.runModal()
            }
        }
        return nil
    }
}
