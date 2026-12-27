import AppKit

/// Le logo de l'appli vient des fichiers de Resources/logo : pour en changer, remplace-les.
/// Les autres logos proposés sont dessinés en code. Tous sont teintés en noir ou en blanc selon le fond.
enum LogoMark: String, CaseIterable, Codable {
    case brand, bubble, key, wave, letter, custom

    var label: String {
        switch self {
        case .brand: App.name
        case .bubble: "Bulle"
        case .key: "Touche"
        case .wave: "Onde"
        case .letter: "Lettre"
        case .custom: "Mon image"
        }
    }

    /// Tracé dans un carré de 100, origine en bas à gauche, à remplir en pair-impair.
    var path: CGPath {
        let p = CGMutablePath()
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) {
            p.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil))
        }
        func bars(_ heights: [CGFloat], width: CGFloat, gap: CGFloat, centerY: CGFloat) {
            var x = 50 - (CGFloat(heights.count) * width + CGFloat(heights.count - 1) * gap) / 2
            for h in heights { box(x, centerY - h / 2, width, h, width / 2); x += width + gap }
        }
        switch self {
        case .brand, .bubble, .custom:
            // Une touche de clavier avec une queue de bulle, d'un seul tenant.
            let l: CGFloat = 8, r: CGFloat = 92, t: CGFloat = 94, b: CGFloat = 24, c: CGFloat = 22
            p.move(to: CGPoint(x: l + c, y: t))
            p.addArc(tangent1End: CGPoint(x: r, y: t), tangent2End: CGPoint(x: r, y: b), radius: c)
            p.addArc(tangent1End: CGPoint(x: r, y: b), tangent2End: CGPoint(x: l, y: b), radius: c)
            p.addLine(to: CGPoint(x: 48, y: b))
            p.addLine(to: CGPoint(x: 27, y: 6))
            p.addLine(to: CGPoint(x: 27, y: b))
            p.addArc(tangent1End: CGPoint(x: l, y: b), tangent2End: CGPoint(x: l, y: t), radius: c)
            p.addArc(tangent1End: CGPoint(x: l, y: t), tangent2End: CGPoint(x: r, y: t), radius: c)
            p.closeSubpath()
            bars([18, 40, 26], width: 9, gap: 9, centerY: 59)
        case .key:
            box(6, 6, 88, 88, 24)
            box(15, 15, 70, 70, 16)
            bars([18, 38, 24], width: 8, gap: 8, centerY: 50)
        case .wave:
            bars([26, 58, 88, 46, 22], width: 11, gap: 9, centerY: 50)
        case .letter:
            box(6, 6, 88, 88, 26)
            let font = NSFont.systemFont(ofSize: 66, weight: .black)
            let ct = font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 66) } ?? font
            var char: UniChar = 66, glyph = CGGlyph()
            CTFontGetGlyphsForCharacters(ct, &char, &glyph, 1)
            if let g = CTFontCreatePathForGlyph(ct, glyph, nil) {
                let bounds = g.boundingBox
                p.addPath(g, transform: CGAffineTransform(translationX: 50 - bounds.midX, y: 50 - bounds.midY))
            }
        }
        return p
    }

    /// Image « modèle » : macOS la teinte en noir ou en blanc selon le fond.
    func image(size: CGFloat) -> NSImage {
        // Le dessin de la barre des menus est prévu pour 18 points, le SVG pour le reste.
        if self == .brand || self == .custom, let file = NSImage(named: size <= 18 ? "LogoMenuTemplate" : "Logo")?.copy() as? NSImage {
            file.size = NSSize(width: size, height: size)
            file.isTemplate = true
            return file
        }
        let mark = path
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: rect.width / 100, y: rect.height / 100)
            context.addPath(mark)
            context.setFillColor(.black)
            context.fillPath(using: .evenOdd)
            return true
        }
        image.isTemplate = true
        return image
    }
}
