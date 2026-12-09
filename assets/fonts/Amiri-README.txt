Amiri Regular and Amiri Bold, version 1.003.
Source: https://github.com/aliftype/amiri/tree/1.003/fonts
License: Amiri-OFL.txt (SIL Open Font License 1.1).

Used for embedded PDF text export because Amiri maps all Arabic presentation
forms (U+FB50..U+FDFF and U+FE70..U+FEFF, including lam-alef ligatures),
Arabic diacritics, Arabic-Indic digits, Arabic/Latin punctuation, dashes, and
superscripts (²/³) directly in cmap with proper advance widths.

NotoKufiArabic remains the Flutter UI font, but it provides contextual forms
only through OpenType GSUB (201 of the 242 forms emitted by package:bidi are
absent from its cmap), which causes zero-width overlapping glyphs in package:pdf.
