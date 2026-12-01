internal import CAdw
import DistantoKit
import Foundation

/// The app's picture (`Illustration`, the same as the macOS app's) in the light or dark style, as
/// wide as `width`; drawn from SVG at twice the size, so it stays sharp on a scaled display. When
/// the system cannot load SVG, a plain computer icon in the accent colour.
@MainActor
func illustration(width: Int32) -> Widget? {
    let height = Int32((Double(width) * Illustration.height / Illustration.width).rounded())
    let dark = adw_style_manager_get_dark(adw_style_manager_get_default()) != 0
    let svg = Data(Illustration.svg(dark: dark).utf8)
    let bytes = svg.withUnsafeBytes { g_bytes_new($0.baseAddress, gsize($0.count)) }
    defer { g_bytes_unref(bytes) }
    let stream = g_memory_input_stream_new_from_bytes(bytes)
    defer { g_object_unref(UnsafeMutableRawPointer(stream)) }
    guard let pixbuf = gdk_pixbuf_new_from_stream_at_scale(stream, width * 2, height * 2, 1, nil, nil) else {
        return icon("computer-symbolic", size: width, "accent")
    }
    defer { g_object_unref(UnsafeMutableRawPointer(pixbuf)) }
    let texture = gdk_texture_new_for_pixbuf(pixbuf)
    defer { g_object_unref(UnsafeMutableRawPointer(texture)) }
    let picture = gtk_picture_new_for_paintable(texture)
    gtk_picture_set_content_fit(cast(picture), GTK_CONTENT_FIT_CONTAIN)
    gtk_picture_set_can_shrink(cast(picture), 1)
    gtk_widget_set_size_request(picture, width, height)
    gtk_widget_set_halign(picture, GTK_ALIGN_CENTER)
    gtk_widget_set_valign(picture, GTK_ALIGN_CENTER)
    return picture
}
