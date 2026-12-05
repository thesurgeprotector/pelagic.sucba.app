import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// A small read-only XML tree, built with Foundation's `XMLParser`, so
/// import parsers can walk documents by path. Element names are matched
/// case-insensitively and without namespace prefixes, since dive apps
/// differ in both.
final class XElement: @unchecked Sendable {
    let name: String
    let attributes: [String: String]
    private(set) var children: [XElement] = []
    fileprivate(set) var text = ""

    init(name: String, attributes: [String: String]) {
        self.name = XElement.normalize(name)
        var lowered: [String: String] = [:]
        for (key, value) in attributes { lowered[XElement.normalize(key)] = value }
        self.attributes = lowered
    }

    fileprivate func append(_ child: XElement) { children.append(child) }

    static func normalize(_ name: String) -> String {
        (name.split(separator: ":").last.map(String.init) ?? name).lowercased()
    }

    /// Trimmed text content, nil when empty.
    var value: String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func attribute(_ name: String) -> String? {
        attributes[XElement.normalize(name)].flatMap { $0.isEmpty ? nil : $0 }
    }

    func child(_ name: String) -> XElement? {
        let key = XElement.normalize(name)
        return children.first { $0.name == key }
    }

    func children(_ name: String) -> [XElement] {
        let key = XElement.normalize(name)
        return children.filter { $0.name == key }
    }

    /// Follows a "/"-separated path of child names: `element["site/name"]`.
    subscript(path: String) -> XElement? {
        var current: XElement? = self
        for part in path.split(separator: "/") { current = current?.child(String(part)) }
        return current
    }

    /// Text at a path, nil when missing or empty.
    func string(_ path: String) -> String? { self[path]?.value }

    /// Number at a path. Accepts "," as the decimal separator.
    func number(_ path: String) -> Double? { string(path).flatMap(XElement.parseNumber) }

    /// Every descendant with this name, depth first.
    func descendants(_ name: String) -> [XElement] {
        let key = XElement.normalize(name)
        var result: [XElement] = []
        for child in children {
            if child.name == key { result.append(child) }
            result.append(contentsOf: child.descendants(name))
        }
        return result
    }

    static func parseNumber(_ string: String) -> Double? {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        return Double(trimmed) ?? Double(trimmed.replacingOccurrences(of: ",", with: "."))
    }

    /// Parses a document. Throws `ImportError.unreadable` on malformed XML.
    static func parse(_ data: Data) throws -> XElement {
        let builder = TreeBuilder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        parser.shouldProcessNamespaces = false
        guard parser.parse(), let root = builder.root else {
            throw ImportError.unreadable(parser.parserError?.localizedDescription ?? "Not valid XML")
        }
        return root
    }
}

private final class TreeBuilder: NSObject, XMLParserDelegate {
    var root: XElement?
    private var stack: [XElement] = []

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let element = XElement(name: elementName, attributes: attributeDict)
        if let parent = stack.last { parent.append(element) } else { root = element }
        stack.append(element)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        _ = stack.popLast()
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        stack.last?.text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let string = String(data: CDATABlock, encoding: .utf8) { stack.last?.text += string }
    }
}
