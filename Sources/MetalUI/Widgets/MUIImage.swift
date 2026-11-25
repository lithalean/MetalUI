//
//  MUIImage.swift
//  MetalUI
//
//  Textured image widget (posters, artwork) plus MUILayer, the layer-break
//  widget that lifts everything after it above everything before it.
//
//  Images reference pixels by MUIImageRef; the host registers the CGImage
//  in its MUIImageLibrary (passed to MUIView). An unregistered ref draws
//  nothing, so hosts put a placeholder panel underneath.
//

public struct MUIImage: MUIWidget {
    public let id: MUIID
    public var image: MUIImageRef
    public var frame: MUIRect
    public var cornerRadius: Float
    public var opacity: Float
    public var contentMode: MUIImageContentMode

    public init(id: MUIID, image: MUIImageRef, frame: MUIRect,
                cornerRadius: Float = 0, opacity: Float = 1,
                contentMode: MUIImageContentMode = .fill) {
        self.id = id
        self.image = image
        self.frame = frame
        self.cornerRadius = cornerRadius
        self.opacity = opacity
        self.contentMode = contentMode
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        list.addImage(MUIImageCmd(rect: frame, image: image, cornerRadius: cornerRadius,
                                  opacity: opacity, contentMode: contentMode))
    }
}

/// Layer break: widgets after this draw above widgets before it, whatever
/// their primitive kinds (e.g. a modal panel over a poster grid — without
/// a break, the grid's images and text would batch above the modal's
/// panels).
public struct MUILayer: MUIWidget {
    public let id: MUIID

    public init(id: MUIID) {
        self.id = id
    }

    public func emit(into list: inout MUIDrawList, context: MUIContext) {
        list.addLayerBreak()
    }
}
