/// Formulas as somebody types them, and as they stand in a file.
extension FormulaText {
    /// Functions that came after Excel 2007. Files name them with a mark in front, so that old versions keep them.
    private static let newer = Set("""
        ACOT ACOTH AGGREGATE ANCHORARRAY ARABIC ARRAYTOTEXT BASE BETA.DIST BETA.INV BINOM.DIST BINOM.DIST.RANGE
        BINOM.INV BITAND BITLSHIFT BITOR BITRSHIFT BITXOR BYCOL BYROW CEILING.MATH CEILING.PRECISE CHISQ.DIST
        CHISQ.DIST.RT CHISQ.INV CHISQ.INV.RT CHISQ.TEST CHOOSECOLS CHOOSEROWS COMBINA CONCAT CONFIDENCE.NORM
        CONFIDENCE.T COT COTH COVARIANCE.P COVARIANCE.S CSC CSCH DAYS DECIMAL DROP ENCODEURL ERF.PRECISE
        ERFC.PRECISE EXPAND EXPON.DIST F.DIST F.DIST.RT F.INV F.INV.RT F.TEST FILTERXML FLOOR.MATH FLOOR.PRECISE
        FORECAST.ETS FORECAST.LINEAR FORMULATEXT GAMMA GAMMA.DIST GAMMA.INV GAMMALN.PRECISE GAUSS HSTACK
        HYPGEOM.DIST IFNA IFS IMAGE ISFORMULA ISOMITTED ISOWEEKNUM LAMBDA LET LOGNORM.DIST LOGNORM.INV MAKEARRAY MAP
        MAXIFS MINIFS MODE.MULT MODE.SNGL MUNIT NEGBINOM.DIST NORM.DIST NORM.INV NORM.S.DIST NORM.S.INV NUMBERVALUE
        PDURATION PERCENTILE.EXC PERCENTILE.INC PERCENTRANK.EXC PERCENTRANK.INC PERMUTATIONA PHI POISSON.DIST
        QUARTILE.EXC QUARTILE.INC RANDARRAY RANK.AVG RANK.EQ REDUCE RRI SCAN SEC SECH SEQUENCE SHEET SHEETS SINGLE
        SKEW.P SORTBY STDEV.P STDEV.S SWITCH T.DIST T.DIST.2T T.DIST.RT T.INV T.INV.2T T.TEST TAKE TEXTAFTER
        TEXTBEFORE TEXTJOIN TEXTSPLIT TOCOL TOROW UNICHAR UNICODE UNIQUE VALUETOTEXT VAR.P VAR.S VSTACK WEBSERVICE
        WEIBULL.DIST WRAPCOLS WRAPROWS XLOOKUP XMATCH XOR Z.TEST
        """.split { $0 == " " || $0 == "\n" }.map(String.init))
    /// Two of them have another mark.
    private static let newest: Set<String> = ["FILTER", "SORT"]

    /// - Parameter text: from a file, without the "=" in front.
    public static func shown(_ text: String) -> String {
        guard text.contains("_xl") else { return text }
        return FormulaScanner.tokens(of: text).map { token in
            guard case .name(let name, nil) = token.kind else { return String(token.text) }
            return plain(name)
        }.joined()
    }

    /// Small letters become capital letters where Excel writes them so, and new functions get their mark.
    /// - Parameter text: as it is typed, without the "=" in front.
    public static func stored(_ text: String) -> String {
        let tokens = FormulaScanner.tokens(of: text)
        var new = ""
        for (index, token) in tokens.enumerated() {
            let isCall = index + 1 < tokens.count && tokens[index + 1].kind == .sign("(")
            switch token.kind {
            case .reference(let reference): new += reference.text
            case .name(let name, nil) where isCall: new += marked(plain(name).uppercased())
            case .name(let name, nil) where ["TRUE", "FALSE"].contains(name.uppercased()): new += name.uppercased()
            default: new += token.text
            }
        }
        return new
    }

    private static func marked(_ name: String) -> String {
        if newest.contains(name) { return "_xlfn._xlws." + name }
        return newer.contains(name) ? "_xlfn." + name : name
    }

    private static func plain(_ name: String) -> String {
        var name = Substring(name)
        for mark in ["_xlfn.", "_xlws."] where name.lowercased().hasPrefix(mark) { name = name.dropFirst(mark.count) }
        return String(name)
    }
}
