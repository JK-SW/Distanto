internal import CAdw
import DistantoKit
import Foundation

/// The app's picture (`Illustration`, the same as the macOS app's), `width` wide, drawn with cairo
/// in the light or dark style and the desktop's accent colour (its style class `illustration`,
/// `AppStyle`): sharp at any scale. `redrawIllustrations` draws it again when the style changes.
@MainActor
func illustration(width: Int32) -> Widget? {
    let area = gtk_drawing_area_new()
    let height = Int32((Double(width) * Illustration.height / Illustration.width).rounded())
    gtk_drawing_area_set_content_width(cast(area), width)
    gtk_drawing_area_set_content_height(cast(area), height)
    gtk_widget_set_halign(area, GTK_ALIGN_CENTER)
    gtk_widget_set_valign(area, GTK_ALIGN_CENTER)
    gtk_widget_add_css_class(area, "illustration")
    gtk_drawing_area_set_draw_func(cast(area), drawIllustration, nil, nil)
    return area
}

/// Draws the pictures under `widget` again (the light or dark style changed): they only paint.
@MainActor
func redrawIllustrations(under widget: Widget?) {
    guard let widget else { return }
    if g_type_check_instance_is_a(UnsafeMutablePointer(OpaquePointer(widget)), gtk_drawing_area_get_type()) != 0 {
        gtk_widget_queue_draw(widget)
    }
    var child = gtk_widget_get_first_child(widget)
    while let current = child {
        redrawIllustrations(under: current)
        child = gtk_widget_get_next_sibling(current)
    }
}

private let drawIllustration: GtkDrawingAreaDrawFunc = { area, cairo, width, height, _ in
    guard let cairo else { return }
    let address = Int(bitPattern: area)
    // GTK draws on the main thread.
    let (dark, accent) = MainActor.assumeIsolated {
        // The style's colour of the picture is the accent (`AppStyle`).
        var color = GdkRGBA()
        gtk_widget_get_color(UnsafeMutablePointer(bitPattern: address), &color)
        return (
            adw_style_manager_get_dark(adw_style_manager_get_default()) != 0,
            Illustration.Color(red: Double(color.red), green: Double(color.green), blue: Double(color.blue))
        )
    }
    cairo_scale(cairo, Double(width) / Illustration.width, Double(height) / Illustration.height)
    for layer in Illustration.layers(dark: dark, accent: accent) {
        cairo_save(cairo)
        if layer.rotation != 0 {
            cairo_translate(cairo, layer.pivot.x, layer.pivot.y)
            cairo_rotate(cairo, layer.rotation * .pi / 180)
            cairo_translate(cairo, -layer.pivot.x, -layer.pivot.y)
        }
        for shape in layer.shapes { draw(shape, cairo) }
        cairo_restore(cairo)
    }
}

private func draw(_ shape: Illustration.Shape, _ cairo: OpaquePointer) {
    switch shape {
    case .roundedRect(let x, let y, let width, let height, let radius, let fill, let stroke, let lineWidth):
        // Circular corners, as the macOS app draws them.
        cairo_new_sub_path(cairo)
        cairo_arc(cairo, x + width - radius, y + radius, radius, -.pi / 2, 0)
        cairo_arc(cairo, x + width - radius, y + height - radius, radius, 0, .pi / 2)
        cairo_arc(cairo, x + radius, y + height - radius, radius, .pi / 2, .pi)
        cairo_arc(cairo, x + radius, y + radius, radius, .pi, 3 * .pi / 2)
        cairo_close_path(cairo)
        switch fill {
        case .color(let color):
            source(color, cairo)
            cairo_fill_preserve(cairo)
        case .verticalGradient(let top, let bottom, let startY, let endY):
            let gradient = cairo_pattern_create_linear(0, startY, 0, endY)
            cairo_pattern_add_color_stop_rgba(gradient, 0, top.red, top.green, top.blue, top.opacity)
            cairo_pattern_add_color_stop_rgba(gradient, 1, bottom.red, bottom.green, bottom.blue, bottom.opacity)
            cairo_set_source(cairo, gradient)
            cairo_fill_preserve(cairo)
            cairo_pattern_destroy(gradient)
        }
        if let stroke {
            source(stroke, cairo)
            cairo_set_line_width(cairo, lineWidth)
            cairo_stroke(cairo)
        }
        cairo_new_path(cairo)
    case .lines(let steps, let color, let width, let roundCaps):
        cairo_new_path(cairo)
        for step in steps {
            switch step {
            case .move(let point): cairo_move_to(cairo, point.x, point.y)
            case .line(let point): cairo_line_to(cairo, point.x, point.y)
            case .arc(let center, let radius, let start, let end, let clockwise):
                // SwiftUI's counterclockwise (y down) goes towards larger angles, as cairo_arc.
                let (first, last) = (start * .pi / 180, end * .pi / 180)
                if clockwise {
                    cairo_arc_negative(cairo, center.x, center.y, radius, first, last)
                } else {
                    cairo_arc(cairo, center.x, center.y, radius, first, last)
                }
            }
        }
        source(color, cairo)
        cairo_set_line_width(cairo, width)
        cairo_set_line_cap(cairo, roundCaps ? CAIRO_LINE_CAP_ROUND : CAIRO_LINE_CAP_BUTT)
        cairo_stroke(cairo)
    }
}

private func source(_ color: Illustration.Color, _ cairo: OpaquePointer) {
    cairo_set_source_rgba(cairo, color.red, color.green, color.blue, color.opacity)
}
