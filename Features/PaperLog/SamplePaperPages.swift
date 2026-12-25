#if DEBUG
import UIKit

/// Drawn logbook pages with handwriting, to try the scan without a camera
/// (simulator, previews, tests). Everything on them is a placeholder.
enum SamplePaperPages {
    static let all = [boxes, twoForms, table].map(draw)

    struct Page {
        /// Printed text: x and y in fractions of the page.
        var printed: [(String, Double, Double)]
        var written: [(String, Double, Double)]
    }

    /// One dive, values under their printed labels, imperial.
    static let boxes = Page(
        printed: [
            ("DIVE LOG", 0.40, 0.04),
            ("DIVE NO.", 0.06, 0.10), ("DATE", 0.32, 0.10), ("DIVE SITE", 0.56, 0.10),
            ("TIME IN", 0.06, 0.20), ("TIME OUT", 0.32, 0.20), ("BOTTOM TIME", 0.56, 0.20), ("DEPTH (FT)", 0.80, 0.20),
            ("PSI START", 0.06, 0.30), ("PSI END", 0.32, 0.30), ("VISIBILITY", 0.56, 0.30), ("WEIGHT", 0.80, 0.30),
            ("AIR TEMP", 0.06, 0.40), ("WATER TEMP", 0.32, 0.40), ("BUDDY", 0.56, 0.40),
            ("COMMENTS", 0.06, 0.51),
            ("CUMULATIVE TIME", 0.06, 0.88), ("VERIFICATION SIGNATURE", 0.50, 0.88),
        ],
        written: [
            ("23", 0.07, 0.125), ("6/14/2015", 0.32, 0.125), ("Sample Wall", 0.56, 0.125),
            ("9:40 am", 0.06, 0.225), ("10:25 am", 0.32, 0.225), ("42", 0.58, 0.225), ("72", 0.82, 0.225),
            ("3000", 0.06, 0.325), ("700", 0.33, 0.325), ("60 ft", 0.56, 0.325), ("14 lbs", 0.80, 0.325),
            ("88 F", 0.06, 0.425), ("81 F", 0.32, 0.425), ("Alex Sample", 0.56, 0.425),
            ("Two turtles near the top of the wall.", 0.07, 0.545), ("Strong current on the way back.", 0.07, 0.590),
            ("15:20", 0.08, 0.905),
        ]
    )

    /// Two dives, values beside their labels, metric.
    static let twoForms: Page = {
        var page = Page(printed: [], written: [])
        let dives = [
            ["24", "25/03/2019", "Sample Reef", "18.5 m", "47 min", "10:30", "200 bar", "60 bar", "Kim Example"],
            ["25", "26/03/2019", "Sample Arch", "24 m", "39 min", "14:15", "210 bar", "50 bar", "Kim Example"],
        ]
        let fields = [("Dive No:", 0.06, 0.0), ("Date:", 0.55, 0.0), ("Dive Site:", 0.06, 0.05), ("Max Depth:", 0.06, 0.10), ("Dive Time:", 0.55, 0.10),
                      ("Time In:", 0.06, 0.15), ("Start:", 0.55, 0.15), ("End:", 0.06, 0.20), ("Divemaster:", 0.55, 0.20)]
        for (n, values) in dives.enumerated() {
            for (field, value) in zip(fields, values) {
                let y = 0.08 + field.2 + Double(n) * 0.45
                page.printed.append((field.0, field.1, y))
                page.written.append((value, field.1 + 0.19, y - 0.004))
            }
        }
        return page
    }()

    /// One dive per row.
    static let table: Page = {
        let columns = [0.04, 0.12, 0.30, 0.56, 0.70, 0.80, 0.90]
        let rows = [["26", "20/7/2021", "Sample North", "18", "45", "200", "50"], ["27", "21/7/2021", "Sample South", "12", "52", "210", "70"], ["28", "22/7/2021", "Sample East", "31", "38", "200", "60"]]
        return Page(
            printed: zip(["No.", "Date", "Dive Site", "Depth (m)", "Time", "Start", "End"], columns).map { ($0, $1, 0.08) },
            written: rows.enumerated().flatMap { r, row in zip(row, columns).map { ($0, $1, 0.13 + Double(r) * 0.06) } }
        )
    }()

    static func draw(_ page: Page) -> Data {
        let size = CGSize(width: 1500, height: 2000)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { context in
            UIColor(red: 0.98, green: 0.97, blue: 0.93, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            func text(_ items: [(String, Double, Double)], _ font: UIFont, _ color: UIColor) {
                for (string, x, y) in items {
                    (string as NSString).draw(at: CGPoint(x: x * size.width, y: y * size.height), withAttributes: [.font: font, .foregroundColor: color])
                }
            }
            text(page.printed, .systemFont(ofSize: 28, weight: .medium), .darkGray)
            text(page.written, UIFont(name: "BradleyHandITCTT-Bold", size: 46) ?? .italicSystemFont(ofSize: 46), UIColor(red: 0.1, green: 0.2, blue: 0.55, alpha: 1))
        }
    }
}
#endif
