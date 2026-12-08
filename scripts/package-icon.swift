import Foundation
import ImageIO

// Package already-sized PNG representations. No pixels are changed here.
// This also works where iconutil's encoder service is unavailable.
let arguments = CommandLine.arguments
guard arguments.count == 3 else { fatalError("Uso: package-icon iconset output.icns") }
let folder = URL(fileURLWithPath: arguments[1])
let destination = URL(fileURLWithPath: arguments[2])
let entries: [(String, String, Int)] = [
    ("icp4", "icon_16x16.png", 16), ("icp5", "icon_32x32.png", 32),
    ("icp6", "icon_32x32@2x.png", 64), ("ic07", "icon_128x128.png", 128),
    ("ic08", "icon_256x256.png", 256), ("ic09", "icon_512x512.png", 512),
    ("ic10", "icon_512x512@2x.png", 1024), ("ic11", "icon_16x16@2x.png", 32),
    ("ic12", "icon_32x32@2x.png", 64), ("ic13", "icon_128x128@2x.png", 256),
    ("ic14", "icon_256x256@2x.png", 512)
]
func sizeData(_ number: Int) -> Data { var value = UInt32(number).bigEndian; return withUnsafeBytes(of: &value) { Data($0) } }
var chunks = Data()
for (type, name, size) in entries {
    let url = folder.appendingPathComponent(name)
    guard let image = CGImageSourceCreateWithURL(url as CFURL, nil), let cg = CGImageSourceCreateImageAtIndex(image, 0, nil), cg.width == size && cg.height == size else { fatalError("PNG non valido: \(name)") }
    let png = try Data(contentsOf: url)
    chunks.append(Data(type.utf8)); chunks.append(sizeData(png.count + 8)); chunks.append(png)
}
var result = Data("icns".utf8); result.append(sizeData(chunks.count + 8)); result.append(chunks)
try result.write(to: destination, options: .atomic)
guard let source = CGImageSourceCreateWithURL(destination as CFURL, nil), CGImageSourceGetCount(source) >= 7 else { fatalError("ICNS non riconosciuto da ImageIO") }
var sizes: Set<Int> = []
for index in 0..<CGImageSourceGetCount(source) {
    guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { fatalError("Rappresentazione ICNS non decodificabile") }
    sizes.insert(image.width)
}
guard Set([16, 32, 64, 128, 256, 512, 1024]).isSubset(of: sizes) else { fatalError("Dimensioni ICNS incomplete") }
print("ICNS verificato con ImageIO: \(CGImageSourceGetCount(source)) rappresentazioni, da 16 a 1024 px")
