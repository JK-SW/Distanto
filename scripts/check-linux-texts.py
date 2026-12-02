"""The Linux app shows only the shared texts (`LocalizedText.translated()` from DistantoKit): no text
of its own may be written into the calls that show text. Xcode's extraction does not see this code.

Usage: python3 -I check-linux-texts.py FILE.swift...   (scripts/check-localization.sh)
Prints each text found as "FAIL: file:line: …" and exits 1; tested by scripts/test-linux-texts.sh.

It reads the sources without a Swift parser: string literals (also multi-line, raw, interpolated),
comments (also nested) and brackets; not regex literals (`/…/`), which the app does not use there.
"""
import re
import sys

# The functions that show text, and which of their arguments are text (by position, from 0).
TEXT_ARGUMENTS = {
    "gtk_button_new_with_label": [0], "gtk_button_new_with_mnemonic": [0], "gtk_button_set_label": [1],
    "gtk_check_button_new_with_label": [0], "gtk_check_button_new_with_mnemonic": [0],
    "gtk_check_button_set_label": [1], "gtk_toggle_button_new_with_label": [0],
    "gtk_toggle_button_new_with_mnemonic": [0], "gtk_link_button_new_with_label": [1],
    "gtk_menu_button_set_label": [1], "gtk_label_new": [0], "gtk_label_new_with_mnemonic": [0],
    "gtk_label_set_text": [1], "gtk_label_set_text_with_mnemonic": [1], "gtk_label_set_label": [1],
    "gtk_label_set_markup": [1], "gtk_widget_set_tooltip_text": [1], "gtk_widget_set_tooltip_markup": [1],
    "gtk_window_set_title": [1], "gtk_file_dialog_set_title": [1], "gtk_file_dialog_set_accept_label": [1],
    "gtk_file_filter_set_name": [1], "gtk_string_list_append": [1], "gtk_string_list_splice": [3],
    "gtk_entry_set_placeholder_text": [1], "gtk_editable_set_text": [1], "gtk_text_buffer_set_text": [1],
    "gtk_text_buffer_insert": [2], "g_menu_append": [1], "g_menu_item_new": [0],
    "adw_dialog_set_title": [1], "adw_alert_dialog_new": [0, 1], "adw_alert_dialog_add_response": [2],
    "adw_alert_dialog_set_heading": [1], "adw_alert_dialog_set_body": [1], "adw_button_content_set_label": [1],
    "adw_action_row_set_subtitle": [1], "adw_expander_row_set_subtitle": [1], "adw_preferences_row_set_title": [1],
    "adw_preferences_group_set_title": [1], "adw_preferences_group_set_description": [1],
    "adw_preferences_page_set_title": [1], "adw_status_page_set_title": [1], "adw_status_page_set_description": [1],
    "adw_navigation_page_new": [1], "adw_navigation_page_set_title": [1], "adw_window_title_new": [0, 1],
    "adw_window_title_set_title": [1], "adw_window_title_set_subtitle": [1], "adw_toast_new": [0],
    "adw_toast_set_title": [1], "adw_toast_set_button_label": [1], "adw_banner_new": [0],
    "adw_banner_set_title": [1], "adw_banner_set_button_label": [1],
    "adw_about_dialog_set_application_name": [1], "adw_about_dialog_set_comments": [1],
    "adw_about_dialog_set_license": [1], "adw_about_dialog_add_link": [1],
    "adw_about_dialog_set_developer_name": [1], "adw_about_dialog_set_copyright": [1],
    "adw_about_dialog_set_release_notes": [1], "adw_about_dialog_add_credit_section": [1],
    "adw_about_dialog_add_acknowledgement_section": [1], "adw_about_dialog_add_legal_section": [1, 4],
}
# The app's own functions and types that show a text they are given (add each new one); called
# directly or on anything (`self.label(…)`, `choice.replaceOptions(…)`).
HELPERS = {
    "label": [0], "noteLabel": [0], "setPlaceholder": [1], "buttonContent": [0],
    "comboRow": [1], "Choice": [1], "replaceOptions": [0],  # the options' titles
}
ALLOWED = {"Distanto"}  # the app's name is not translated


def string_end(text, i):
    """The index after the string literal starting at i (`"…"`, `\"\"\"…\"\"\"`, raw `#"…"#`)."""
    hashes = len(text[i:]) - len(text[i:].lstrip("#"))
    i += hashes
    quote = '"""' if text.startswith('"""', i) else '"'
    close, escape = quote + "#" * hashes, "\\" + "#" * hashes
    i += len(quote)
    while i < len(text) and not text.startswith(close, i):
        if text.startswith(escape + "(", i):
            i = group_end(text, i + len(escape))
        elif text.startswith(escape, i):
            i += len(escape) + 1
        else:
            i += 1
    return i + len(close)


def starts_string(text, i):
    return text[i] == '"' or (text[i] == "#" and text[i:].lstrip("#").startswith('"'))


def group_end(text, i):
    """The index after the bracket that closes the one at i."""
    depth = 0
    while i < len(text):
        if starts_string(text, i):
            i = string_end(text, i)
            continue
        if text[i] in "([{":
            depth += 1
        elif text[i] in ")]}":
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    return i


def comment_end(text, i):
    """The index after the comment starting at i (block comments nest in Swift)."""
    if text.startswith("//", i):
        end = text.find("\n", i)
        return len(text) if end < 0 else end
    depth, i = 1, i + 2
    while i < len(text) and depth:
        if text.startswith("/*", i):
            depth, i = depth + 1, i + 2
        elif text.startswith("*/", i):
            depth, i = depth - 1, i + 2
        else:
            i += 1
    return i


def without_comments(text):
    """The source with its comments blanked out (line breaks kept, so the line numbers stay)."""
    out, i = [], 0
    while i < len(text):
        if text.startswith("//", i) or text.startswith("/*", i):
            end = comment_end(text, i)
            out.append(re.sub(r"[^\n]", " ", text[i:end]))
        elif starts_string(text, i):
            end = string_end(text, i)
            out.append(text[i:end])
        else:
            end = i + 1
            out.append(text[i])
        i = end
    return "".join(out)


def arguments(text, start):
    """The top-level arguments of the call whose parenthesis is at start."""
    found, i, piece_start, end = [], start + 1, start + 1, group_end(text, start) - 1
    while i < end:
        if starts_string(text, i):
            i = string_end(text, i)
            continue
        if text[i] in "([{":
            i = group_end(text, i)
            continue
        if text[i] == ",":
            found.append(text[piece_start:i])
            piece_start = i + 1
        i += 1
    found.append(text[piece_start:end])
    return found


def literal_texts(literal):
    """What a string literal writes itself (escapes and interpolated values left out), then what the
    literals inside its interpolations write."""
    hashes = len(literal) - len(literal.lstrip("#"))
    body = literal.strip("#")
    body = body[3:-3] if body.startswith('"""') else body[1:-1]
    escape, own, inner, i = "\\" + "#" * hashes, [], [], 0
    while i < len(body):
        if body.startswith(escape + "(", i):
            end = group_end(body, i + len(escape))
            inner += written_texts(body[i + len(escape) + 1:end - 1])
            i = end
        elif body.startswith(escape + "u{", i):
            i = body.find("}", i) + 1 or len(body)
        elif body.startswith(escape, i):
            i += len(escape) + 1
        else:
            own.append(body[i])
            i += 1
    return ["".join(own)] + inner


def written_texts(expression):
    """What the string literals anywhere in an expression write (in other calls' arguments too)."""
    texts, i = [], 0
    while i < len(expression):
        if starts_string(expression, i):
            end = string_end(expression, i)
            texts += literal_texts(expression[i:end])
            i = end
        else:
            i += 1
    return texts


CALLS = re.compile(
    r"(?<![\w.])(" + "|".join(TEXT_ARGUMENTS) + r")\(|(?<!\w)(" + "|".join(HELPERS) + r")\(")


def problems(path, source):
    source = without_comments(source)
    for call in CALLS.finditer(source):
        name = call.group(1) or call.group(2)
        if re.search(r"(func|init|class|struct|enum)\s+$", source[max(0, call.start() - 8):call.start()]):
            continue  # a helper's own declaration
        args = arguments(source, call.end() - 1)
        for position in (TEXT_ARGUMENTS | HELPERS)[name]:
            for text in written_texts(args[position]) if position < len(args) else []:
                # Markup's tags and entities (rows and labels may use markup) and format specifiers
                # (`String(format:)`) are not text.
                text = re.sub(r"&\w+;|&#\d+;|</?[A-Za-z]+(?:\s[^<>]*)?/?>", "", text)
                text = re.sub(r"%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?(?:ll|l|h)?[@dDiuUxXoOfeEgGcCsSaAp%]", "", text).strip()
                if re.search(r"[^\W\d_]", text) and text not in ALLOWED:
                    line = source.count("\n", 0, call.start()) + 1
                    yield f"{path.rsplit('/', 1)[-1]}:{line}: {name} shows untranslated text {text!r}"


found = [p for path in sys.argv[1:] for p in problems(path, open(path, encoding="utf-8").read())]
for problem in found:
    print("FAIL:", problem, "(use a shared text, LocalizedText in DistantoKit)")
sys.exit(1 if found else 0)
