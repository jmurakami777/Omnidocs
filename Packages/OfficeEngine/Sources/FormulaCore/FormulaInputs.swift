/// What a formula depends on, known before it is calculated.
struct FormulaInputs {
    private(set) var areas: [CellArea] = []
    /// Has another value each time, such as NOW.
    private(set) var isVolatile = false
    /// Hidden rows count for SUBTOTAL.
    private(set) var needsHiddenRows = false
    /// The first function that this app does not know.
    private(set) var unknown: String?

    private static let deepestName = 16
    private static let volatile: Set<String> = ["NOW", "TODAY", "RAND", "RANDBETWEEN"]
    /// They only look at where the cells are, and not into them.
    private static let blind: Set<String> = ["ROW", "COLUMN", "ROWS", "COLUMNS"]

    init(_ formula: Formula, sheet: Int, cell: CellPosition, _ source: any CellSource) {
        add(formula, sheet, cell, source, depth: 0)
        areas = Array(Set(areas))
    }

    private mutating func add(
        _ formula: Formula, _ sheet: Int, _ cell: CellPosition, _ source: any CellSource, depth: Int
    ) {
        switch formula {
        case .value, .nothing, .list: break
        case .reference(let reference):
            if let area = Self.area(reference, sheet, source) { areas.append(area) }
        case .table(let name, let part):
            if let area = source.table(name, part: part, sheet: sheet, row: cell.row) { areas.append(area) }
        case .name(let name, let owner):
            let home = owner.flatMap { source.sheet(named: $0) } ?? sheet
            guard depth < Self.deepestName, let inner = source.definition(name, sheet: home) else { return }
            add(inner, sheet, cell, source, depth: depth + 1)
        case .negative(let part), .positive(let part), .percent(let part), .group(let part):
            add(part, sheet, cell, source, depth: depth)
        case .pair(.range, let left, let right):
            // One end is calculated, but always from the cells that are named here.
            let before = areas
            areas = []
            add(left, sheet, cell, source, depth: depth)
            add(right, sheet, cell, source, depth: depth)
            areas = before + areas + Self.hulls(of: areas)
        case .pair:
            // A long sum has one level for each sign.
            var rest = formula
            while case .pair(let sign, let left, let right) = rest, sign != .range {
                add(right, sheet, cell, source, depth: depth)
                rest = left
            }
            add(rest, sheet, cell, source, depth: depth)
        case .call(let name, let arguments):
            if Self.volatile.contains(name) { isVolatile = true }
            if name == "SUBTOTAL" { needsHiddenRows = true }
            if unknown == nil, FunctionList.all[name] == nil, ChoiceFunctions.all[name] == nil { unknown = name }
            for argument in arguments {
                if Self.blind.contains(name), case .reference = argument { continue }
                add(argument, sheet, cell, source, depth: depth)
            }
        }
    }

    private static func area(_ reference: CellReference, _ sheet: Int, _ source: any CellSource) -> CellArea? {
        guard let name = reference.sheet else { return CellArea(sheet: sheet, range: reference.range) }
        return source.sheet(named: name).map { CellArea(sheet: $0, range: reference.range) }
    }

    /// For each sheet, everything between the outermost cells.
    private static func hulls(of areas: [CellArea]) -> [CellArea] {
        var hulls: [Int: CellRange] = [:]
        for area in areas { hulls[area.sheet] = hulls[area.sheet]?.union(area.range) ?? area.range }
        return hulls.map { CellArea(sheet: $0.key, range: $0.value) }
    }
}
