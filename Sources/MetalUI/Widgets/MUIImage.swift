//
//  MUIImage.swift
//  MetalUI
//
//  Image widget: a poster, artwork, or (with `tint`) a template icon such
//  as an SF Symbol. Pixels come from an MUIImageSource; the renderer loads
//  and caches the texture and resolves the content mode once the image's
//  size is known. Nothing is drawn until a background load finishes.
//

public struct MUIImage: MUIWidget {
    public let id: MUIID
    public var source: MUIImageSource
    public var frame: MUIRect
    public var contentMode: MUIContentMode
    public var cornerRadius: Float
    /// Template color; nil draws the image's own colors.
    public var tint: MUIColor?
    public var opacity: Float

    public init(id: MUIID, _ source: MUIImageSource, frame: MUIRect,
                contentMode: MUIContentMode = .fit, cornerRadius: Float = 0,
                tint: MUIColor? = nil, opacity: Float = 1) {
        self.id = id
        self.source = source
        self.frame = frame
        self.contentMode = contentMode
        self.cornerRadius = cornerRadius
        self.tint = tint
        self.opacity = opacity
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        list.addImage(MUIImageCmd(rect: frame, source: source, contentMode: contentMode,
                                  cornerRadius: cornerRadius, tint: tint, opacity: opacity))
    }
}
