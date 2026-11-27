import Foundation
import CoreGraphics

// Dumps line segments and text of a PDF page: "L x1 y1 x2 y2" and "T x y <string>", in PDF points.
let args = CommandLine.arguments
guard args.count >= 2, let doc = CGPDFDocument(URL(fileURLWithPath: args[1]) as CFURL), let page = doc.page(at: 1) else { exit(2) }

final class State {
    var ctm = CGAffineTransform.identity
    var stack: [CGAffineTransform] = []
    var path: [[CGPoint]] = []
    var current: [CGPoint] = []
    var start = CGPoint.zero
    var tm = CGAffineTransform.identity
    var tlm = CGAffineTransform.identity
    var fontSize: CGFloat = 1
    var out: [String] = []
    func flush(_ stroke: Bool) {
        if !current.isEmpty { path.append(current); current = [] }
        for sub in path where sub.count >= 2 {
            for i in 0..<(sub.count - 1) {
                let a = sub[i], b = sub[i + 1]
                if a != b { out.append(String(format: "L %.2f %.2f %.2f %.2f%@", a.x, a.y, b.x, b.y, stroke ? "" : " f")) }
            }
        }
        path = []
    }
}
let state = State()
let table = CGPDFOperatorTableCreate()!
func num(_ s: CGPDFScannerRef, _ n: Int) -> [CGFloat] {
    var v = [CGFloat](repeating: 0, count: n)
    for i in stride(from: n - 1, through: 0, by: -1) { var r: CGPDFReal = 0; CGPDFScannerPopNumber(s, &r); v[i] = CGFloat(r) }
    return v
}
func op(_ name: String, _ f: @escaping CGPDFOperatorCallback) { CGPDFOperatorTableSetCallback(table, name, f) }
op("q") { _, _ in state.stack.append(state.ctm) }
op("Q") { _, _ in if let t = state.stack.popLast() { state.ctm = t } }
op("cm") { s, _ in let v = num(s, 6); state.ctm = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5]).concatenating(state.ctm) }
op("m") { s, _ in let v = num(s, 2); if !state.current.isEmpty { state.path.append(state.current) }; let p = CGPoint(x: v[0], y: v[1]).applying(state.ctm); state.current = [p]; state.start = p }
op("l") { s, _ in let v = num(s, 2); state.current.append(CGPoint(x: v[0], y: v[1]).applying(state.ctm)) }
op("c") { s, _ in let v = num(s, 6); state.current.append(CGPoint(x: v[4], y: v[5]).applying(state.ctm)) }
op("v") { s, _ in let v = num(s, 4); state.current.append(CGPoint(x: v[2], y: v[3]).applying(state.ctm)) }
op("y") { s, _ in let v = num(s, 4); state.current.append(CGPoint(x: v[2], y: v[3]).applying(state.ctm)) }
op("h") { _, _ in if !state.current.isEmpty { state.current.append(state.start) } }
op("re") { s, _ in
    let v = num(s, 4)
    if !state.current.isEmpty { state.path.append(state.current); state.current = [] }
    let pts = [CGPoint(x: v[0], y: v[1]), CGPoint(x: v[0] + v[2], y: v[1]), CGPoint(x: v[0] + v[2], y: v[1] + v[3]), CGPoint(x: v[0], y: v[1] + v[3]), CGPoint(x: v[0], y: v[1])]
    state.path.append(pts.map { $0.applying(state.ctm) })
}
for o in ["S", "s", "B", "B*", "b", "b*"] { op(o) { _, _ in state.flush(true) } }
for o in ["f", "F", "f*"] { op(o) { _, _ in state.flush(false) } }
op("n") { _, _ in state.current = []; state.path = [] }
op("BT") { _, _ in state.tm = .identity; state.tlm = .identity }
op("Tf") { s, _ in var r: CGPDFReal = 0; CGPDFScannerPopNumber(s, &r); state.fontSize = CGFloat(r) }
op("Td") { s, _ in let v = num(s, 2); state.tlm = CGAffineTransform(translationX: v[0], y: v[1]).concatenating(state.tlm); state.tm = state.tlm }
op("TD") { s, _ in let v = num(s, 2); state.tlm = CGAffineTransform(translationX: v[0], y: v[1]).concatenating(state.tlm); state.tm = state.tlm }
op("Tm") { s, _ in let v = num(s, 6); state.tlm = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5]); state.tm = state.tlm }
func emitText(_ str: String) {
    let p = CGPoint.zero.applying(state.tm).applying(state.ctm)
    state.out.append(String(format: "T %.2f %.2f %@", p.x, p.y, str))
    state.tm = CGAffineTransform(translationX: CGFloat(str.count) * state.fontSize * 0.5, y: 0).concatenating(state.tm)
}
func pdfString(_ obj: CGPDFStringRef) -> String { (CGPDFStringCopyTextString(obj) as String?) ?? "" }
op("Tj") { s, _ in var str: CGPDFStringRef?; if CGPDFScannerPopString(s, &str), let str { emitText(pdfString(str)) } }
op("'") { s, _ in var str: CGPDFStringRef?; if CGPDFScannerPopString(s, &str), let str { emitText(pdfString(str)) } }
op("TJ") { s, _ in
    var arr: CGPDFArrayRef?
    guard CGPDFScannerPopArray(s, &arr), let arr else { return }
    var text = ""
    for i in 0..<CGPDFArrayGetCount(arr) { var str: CGPDFStringRef?; if CGPDFArrayGetString(arr, i, &str), let str { text += pdfString(str) } }
    emitText(text)
}
let cs = CGPDFContentStreamCreateWithPage(page)
let scanner = CGPDFScannerCreate(cs, table, nil)
CGPDFScannerScan(scanner)
let box = page.getBoxRect(.mediaBox)
print(String(format: "PAGE %.2f %.2f", box.width, box.height))
for line in state.out { print(line) }
