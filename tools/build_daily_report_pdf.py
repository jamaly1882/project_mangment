#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
مُولّد «التقرير الفني اليومي» بنفس نموذج التطبيق
(lib/features/assignment/daily_site_report_pdf.dart) لتاريخ محدد.

يُنتج:
  docs/التقرير-اليومي-التجريبي.pdf

الاستخدام:
  python tools/build_daily_report_pdf.py [YYYY-MM-DD]

ملاحظة: هذا مستند نموذج (قالب) ببيانات توضيحية؛ البيانات الحقيقية تُبنى داخل
التطبيق من Firestore عند حفظ التقرير اليومي من شاشة المشرف.
"""
import sys
import datetime
import os
import arabic_reshaper
from bidi.algorithm import get_display
from reportlab.lib.pagesizes import A4
from reportlab.lib.units import mm
from reportlab.lib import colors
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.enums import TA_CENTER, TA_RIGHT, TA_LEFT
from reportlab.lib.utils import ImageReader
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import (BaseDocTemplate, PageTemplate, Frame, Paragraph,
                                Spacer, Table, TableStyle, PageBreak, Image,
                                KeepTogether)

ROOT = "/home/user/project_mangment"
FONTS = os.path.join(ROOT, "assets/fonts")
LOGO = os.path.join(ROOT, "docs/logo/roads_authority_logo.png")
OUT_DIR = os.path.join(ROOT, "docs")

pdfmetrics.registerFont(TTFont("Amiri", os.path.join(FONTS, "Amiri-Regular.ttf")))
pdfmetrics.registerFont(TTFont("Amiri-Bold", os.path.join(FONTS, "Amiri-Bold.ttf")))
pdfmetrics.registerFontFamily("Amiri", normal="Amiri", bold="Amiri-Bold",
                              italic="Amiri", boldItalic="Amiri-Bold")

# ألوان النموذج (مطابقة لثوابت daily_site_report_pdf.dart)
NAVY = colors.HexColor("#173B68")
BORDER = colors.HexColor("#596579")
GRID = colors.HexColor("#87919E")
BANNER = colors.HexColor("#D9E2F3")
YELLOW = colors.HexColor("#F8ECC2")
BEIGE = colors.HexColor("#EFE9DA")
GREENB = colors.HexColor("#DDEBD2")
LABEL = colors.HexColor("#EDEDED")
ORANGE = colors.HexColor("#E8871E")
GRID_LINE = 0.55

_reshaper = arabic_reshaper.ArabicReshaper({"delete_harakat": True})
P_L, P_R = "\ue000", "\ue001"
MIRROR = {"(": ")", ")": "(", "[": "]", "]": "[", "{": "}", "}": "{",
          "\u00ab": "\u00bb", "\u00bb": "\u00ab"}


def _is_ar(c):
    o = ord(c)
    return (0x0600 <= o <= 0x06FF or 0x0750 <= o <= 0x077F or
            0x08A0 <= o <= 0x08FF or 0xFB50 <= o <= 0xFDFF or
            0xFE70 <= o <= 0xFEFF)


def ar(t):
    """تشكيل + ترتيب بصري + عكس أقواس السياق العربي. يدعم <b>…</b> المسبقة."""
    if t is None:
        return ""
    t = str(t)
    # احفظ وسوم العريض ثم أعدها بعد التشكيل
    t = t.replace("<b>", "\x03").replace("</b>", "\x04")
    guarded = t.replace("(", P_L).replace(")", P_R)
    out = get_display(_reshaper.reshape(guarded)).replace(P_L, "(").replace(P_R, ")")
    chars = list(out)
    for i, c in enumerate(chars):
        if c not in MIRROR:
            continue
        near = False
        for rng in (range(i - 1, -1, -1), range(i + 1, len(chars))):
            for j in rng:
                if chars[j] in MIRROR or chars[j].isspace():
                    continue
                near = _is_ar(chars[j])
                break
            if near:
                break
        if near:
            chars[i] = MIRROR[c]
    out = "".join(chars)
    if out.count("\x03") == out.count("\x04"):
        a, b = out.find("\x03"), out.find("\x04")
        f, g = ("<b>", "</b>") if a < b else ("</b>", "<b>")
        out = out.replace("\x03", f).replace("\x04", g)
    else:
        out = out.replace("\x03", "").replace("\x04", "")
    return out


def esc(t):
    return (str(t).replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;"))


def p(text, size=8, bold=False, align=TA_CENTER, color="#000000", leading=None):
    """فقرة عربية مهيّأة."""
    text_color = color if isinstance(color, colors.Color) else colors.HexColor(color)
    style = ParagraphStyle("x", fontName="Amiri-Bold" if bold else "Amiri",
                           fontSize=size, leading=leading or size * 1.35,
                           alignment=align, textColor=text_color)
    label = text if ("<b>" in str(text)) else esc(text)
    visual = ar(label) if "<b>" not in str(text) else ar(label)
    return Paragraph(visual, style)


# ---------------------------------------------------------------- بيانات النموذج
def hijri(d):
    try:
        from hijri_converter import Gregorian
        h = Gregorian(d.year, d.month, d.day).to_hijri()
        months = ["", "محرم", "صفر", "ربيع الأول", "ربيع الثاني", "جمادى الأولى",
                  "جمادى الآخرة", "رجب", "شعبان", "رمضان", "شوال", "ذو القعدة",
                  "ذو الحجة"]
        return "%d %s %dهـ" % (h.day, months[h.month], h.year)
    except Exception:
        return ""


WEEKDAYS = {0: "الإثنين", 1: "الثلاثاء", 2: "الأربعاء", 3: "الخميس",
            4: "الجمعة", 5: "السبت", 6: "الأحد"}


def money(v):
    s = "{:,.2f}".format(v).rstrip("0").rstrip(".")
    return s


def qty(v):
    return "{:,.2f}".format(v)


def pct(v):
    return "{:.2f}%".format(v)


PROJECT = {
    "name": "مشروع تأهيل وتحسين الطرق الداخلية والأرصفة — الجزيرة الوسطية",
    "governorate": "أمانة العاصمة",
    "district": "السبعين",
    "contract": 268500000.0,
    "duration": 365,
    "report_no": 7,
    "engineer": "أحمد علي الشرعبي",
    "officer": "م/ يوسف عبدالله المقطري",
}

ITEMS = [
    # رقم، الوصف، الوحدة، سعر الوحدة، الكمية التعاقدية، سابق، حالي، ملاحظات
    (1, "أعمال الحفر وتهيئة الموقع للطبقة الأساسية", "م3", 3200, 4800, 3120, 210, ""),
    (2, "تنفيذ طبقة الأساس قراءة 20 سم مخلوطة", "م3", 14500, 1860, 1215, 96, ""),
    (3, "أعمال الأسفلت الناعم طبقة (5) سم", "م2", 12800, 14200, 9130, 980, "بمعدل 3 مسارات"),
    (4, "تنفيذ أرصفة جانبية ببلاط انترلوك", "م2", 9500, 2400, 1260, 180, ""),
    (5, "أعمال البردورات (بردورة خرسانية)", "م.ط", 4200, 3100, 1980, 240, ""),
    (6, "أعمال تصريف مياه الأمطار (مواسير 400 مم)", "م.ط", 18500, 640, 380, 44, ""),
    (7, "طلاء الشوارع بخطوط المرور العاكسة", "م2", 2100, 1850, 0, 0, "لم يبدأ"),
]


def boq_rows():
    rows = []
    totals = {"prev": 0.0, "cur": 0.0, "cur_val": 0.0, "all_qty": 0.0, "all_val": 0.0}
    for (no, desc, unit, price, contract_q, prev, cur, note) in ITEMS:
        cur_val = cur * price
        all_qty = prev + cur
        all_val = all_qty * price
        ach = (all_qty / contract_q * 100) if contract_q else 0.0
        totals["prev"] += prev * price
        totals["cur"] += cur_val
        totals["all_qty"] += all_qty
        totals["all_val"] += all_val
        rows.append([str(no), desc, unit, money(price), qty(contract_q),
                     qty(prev), qty(cur), money(cur_val), qty(all_qty),
                     money(all_val), pct(ach), note])
    return rows, totals


WORKS = [
    (1, "استكمال أعمال الحفر وتهيئة الموقع في القطاع (ب) بطول 120 م", "البند رقم 1"),
    (2, "فرش وتسوية طبقة الأساس قراءة 20 سم في القطاع (ب)", "البند رقم 2"),
    (3, "تنفيذ طبقة الأسفلت الناعم 5 سم في أول 280 م2 من القطاع (ب)", "البند رقم 3"),
    (4, "تركيب بلاط الانترلوك للأرصفة الجانبية جهة الشرق", "البند رقم 4"),
    (5, "صب بردورات خرسانية وضبط المنسوب على الشارع الرئيسي", "البند رقم 5"),
    (6, "تمديد مواسير التصريف وتنفيذ غرف التفتيش عند التقاطع", "البند رقم 6"),
    (7, "أعمال القياس والرفع المساحي والنظافة العامة للموقع", "أعمال عامة"),
]


def build(date):
    day = WEEKDAYS[date.weekday()]
    date_text = date.strftime("%Y/%m/%d")
    hijri_text = hijri(date)
    rows, totals = boq_rows()
    contract_value = PROJECT["contract"]

    page_w = A4[0] - 24 * mm

    # ---------------- ترويسة الصفحات الداخلية ----------------
    logo_img = ImageReader(LOGO)

    def header(banner, full=True):
        st = ParagraphStyle("s", fontName="Amiri-Bold", fontSize=10,
                            leading=13, alignment=TA_RIGHT, textColor=NAVY)
        left = [Paragraph(ar("الجمهورية اليمنية"), st),
                Paragraph(ar("محافظة %s" % PROJECT["governorate"]),
                          ParagraphStyle("s2", parent=st, fontSize=9)),
                Paragraph(ar("الوحدة التنفيذية لصيانة الطرق والأماكن العامة"),
                          ParagraphStyle("s3", parent=st, fontSize=8.5,
                                         fontName="Amiri"))]
        info = [[p("اليوم :", 7.5, True, TA_CENTER), p(day, 7.5),
                 p("التاريخ :", 7.5, True), p(date_text, 7.5),
                 p("الموافق :", 7.5, True), p(hijri_text, 7.5),
                 p("العدد :", 7.5, True), p("( %d )" % PROJECT["report_no"], 7.5)]]
        inner = page_w - 8 * mm
        it = Table(info, colWidths=[x * inner for x in
                                    (0.075, 0.10, 0.08, 0.13, 0.09, 0.19, 0.08, 0.10)])
        it.setStyle(TableStyle([("GRID", (0, 0), (-1, -1), GRID_LINE, GRID),
                                ("BACKGROUND", (0, 0), (0, 0), LABEL),
                                ("BACKGROUND", (2, 0), (2, 0), LABEL),
                                ("BACKGROUND", (4, 0), (4, 0), LABEL),
                                ("BACKGROUND", (6, 0), (6, 0), LABEL),
                                ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
                                ("TOPPADDING", (0, 0), (-1, -1), 3),
                                ("BOTTOMPADDING", (0, 0), (-1, -1), 3)]))
        rows_ = [[left, Image(LOGO, width=52, height=38)]]
        top = Table(rows_, colWidths=[page_w * 0.72, page_w * 0.28])
        top.setStyle(TableStyle([("VALIGN", (0, 0), (-1, -1), "TOP"),
                                 ("LEFTPADDING", (0, 0), (-1, -1), 0),
                                 ("RIGHTPADDING", (0, 0), (-1, -1), 0),
                                 ("ALIGN", (1, 0), (1, 0), "RIGHT")]))
        parts = [top, Spacer(1, 2 * mm),
                 Table([[p(banner, 9, True)]], colWidths=[page_w],
                       style=TableStyle([("BACKGROUND", (0, 0), (-1, -1), BANNER),
                                         ("BOX", (0, 0), (-1, -1), GRID_LINE, GRID),
                                         ("TOPPADDING", (0, 0), (-1, -1), 4),
                                         ("BOTTOMPADDING", (0, 0), (-1, -1), 4)])),
                 Spacer(1, 1.5 * mm), it]
        if full:
            info2 = [[p("اسم المشروع", 7.5, True), p(PROJECT["name"], 7.5),
                      p("المديرية :", 7.5, True), p(PROJECT["district"], 7.5),
                      p("قيمة العقد", 7.5, True),
                      p("%s ريال" % money(contract_value), 7.5),
                      p("مدة العقد", 7.5, True), p("%d يوم" % PROJECT["duration"], 7.5)]]
            it2 = Table(info2, colWidths=[x * inner for x in
                                          (0.10, 0.30, 0.08, 0.11, 0.09, 0.16, 0.08, 0.08)])
            it2.setStyle(TableStyle([("GRID", (0, 0), (-1, -1), GRID_LINE, GRID),
                                     ("BACKGROUND", (0, 0), (0, 0), LABEL),
                                     ("BACKGROUND", (2, 0), (2, 0), LABEL),
                                     ("BACKGROUND", (4, 0), (4, 0), LABEL),
                                     ("BACKGROUND", (6, 0), (6, 0), LABEL),
                                     ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
                                     ("TOPPADDING", (0, 0), (-1, -1), 3),
                                     ("BOTTOMPADDING", (0, 0), (-1, -1), 3)]))
            parts += [Spacer(1, 1.5 * mm), it2]
        box = Table([[parts]], colWidths=[page_w])
        box.setStyle(TableStyle([("BOX", (0, 0), (-1, -1), 0.8, BORDER),
                                 ("LEFTPADDING", (0, 0), (-1, -1), 5),
                                 ("RIGHTPADDING", (0, 0), (-1, -1), 5),
                                 ("TOPPADDING", (0, 0), (-1, -1), 5),
                                 ("BOTTOMPADDING", (0, 0), (-1, -1), 5)]))
        return box

    # ---------------- تذييل التوقيعات ----------------
    def footer(canv, doc):
        canv.saveState()
        y = 12 * mm
        w = A4[0]
        half = (w - 30 * mm) / 2
        for i, (title, name) in enumerate((("المهندس المنفذ", PROJECT["engineer"]),
                                           ("ضابط القطاع", PROJECT["officer"]))):
            x = 15 * mm + i * (half + 0)
            box = Table([[p(title, 8, True), p("م/ %s" % name, 8)]],
                        colWidths=[half * 0.42, half * 0.58])
            box.setStyle(TableStyle([("BOX", (0, 0), (-1, -1), GRID_LINE, GRID),
                                     ("VALIGN", (0, 0), (-1, -1), "MIDDLE")]))
            box.wrapOn(canv, half, 10 * mm)
            box.drawOn(canv, x, y)
        canv.setFont("Amiri", 7)
        canv.setFillColor(colors.HexColor("#596579"))
        canv.drawCentredString(w / 2, 7 * mm,
                               ar("صفحة %d" % doc.page))
        canv.restoreState()

    class Doc(BaseDocTemplate):
        def __init__(self, fn, **kw):
            super().__init__(fn, pagesize=A4, leftMargin=12 * mm, rightMargin=12 * mm,
                             topMargin=10 * mm, bottomMargin=24 * mm,
                             **kw)
            f = Frame(self.leftMargin, self.bottomMargin, self.width, self.height, id="n")
            self.addPageTemplates([PageTemplate(id="p", frames=[f], onPage=footer)])

    # ---------------- الغلاف ----------------
    def cover():
        flow = [Spacer(1, 2 * mm)]
        # جدول بيانات الغلاف: أربعة صفوف (اليوم/التاريخ/الموافق/العدد)
        rows_ = [("اليوم :", day), ("التاريخ :", date_text),
                 ("الموافق :", hijri_text), ("العدد :", "( %d )" % PROJECT["report_no"])]
        ti_rows = []
        for lbl, val in rows_:
            ti_rows.append([p(lbl, 9, True, TA_CENTER),
                            p(val, 9, False, TA_CENTER)])
        ti = Table(ti_rows, colWidths=[(page_w * 0.70 - 6 * mm) * 0.32,
                                       (page_w * 0.70 - 6 * mm) * 0.68])
        ti.setStyle(TableStyle([("GRID", (0, 0), (-1, -1), GRID_LINE, GRID),
                                ("BACKGROUND", (0, 0), (0, -1), LABEL),
                                ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
                                ("TOPPADDING", (0, 0), (-1, -1), 4),
                                ("BOTTOMPADDING", (0, 0), (-1, -1), 4)]))
        state = [p("الجمهورية اليمنية", 11, True, TA_RIGHT, NAVY),
                 Spacer(1, 3 * mm),
                 p("محافظة %s" % PROJECT["governorate"], 10, True, TA_RIGHT, NAVY),
                 Spacer(1, 3 * mm),
                 p("الوحدة التنفيذية لصيانة الطرق والأماكن العامة", 9, False, TA_RIGHT)]
        top = Table([[state, ti]], colWidths=[page_w * 0.30, page_w * 0.70])
        top.setStyle(TableStyle([("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
                                 ("BOX", (0, 0), (-1, -1), 0.9, BORDER),
                                 ("TOPPADDING", (0, 0), (-1, -1), 6),
                                 ("BOTTOMPADDING", (0, 0), (-1, -1), 6)]))
        flow += [top, Spacer(1, 12 * mm)]
        proj = Table([[p(PROJECT["name"], 13, True, TA_CENTER, NAVY)],
                      [p("مديرية %s" % PROJECT["district"], 10.5, True, TA_CENTER, NAVY)]],
                     colWidths=[page_w - 8 * mm])
        proj.setStyle(TableStyle([("BOX", (0, 0), (-1, -1), 1.4, NAVY),
                                  ("TOPPADDING", (0, 0), (-1, -1), 8),
                                  ("BOTTOMPADDING", (0, 0), (-1, -1), 8)]))
        flow += [proj, Spacer(1, 8 * mm)]
        pill = Table([[p("التقرير اليومي", 14, True, TA_CENTER, "#FFFFFF")]],
                     colWidths=[62 * mm], hAlign="CENTER")
        pill.setStyle(TableStyle([("BACKGROUND", (0, 0), (-1, -1), NAVY),
                                  ("TOPPADDING", (0, 0), (-1, -1), 7),
                                  ("BOTTOMPADDING", (0, 0), (-1, -1), 7)]))
        flow += [pill, Spacer(1, 7 * mm),
                 Image(LOGO, width=110, height=76, hAlign="CENTER"),
                 Spacer(1, 6 * mm),
                 p("الوحدة التنفيذية لصيانة الطرق والأماكن العامة", 15, True,
                   TA_CENTER, NAVY),
                 Spacer(1, 2 * mm),
                 p("محافظة %s" % PROJECT["governorate"], 13, True, TA_CENTER, ORANGE),
                 Spacer(1, 16 * mm)]
        sign = Table([[p("مهندس المشروع", 11, True, TA_CENTER, NAVY),
                       p("مدير المشروع", 11, True, TA_CENTER, NAVY)]],
                     colWidths=[page_w / 2.2] * 2, rowHeights=[18 * mm],
                     hAlign="CENTER")
        sign.setStyle(TableStyle([("BOX", (0, 0), (-1, -1), 0.9, NAVY),
                                  ("INNERGRID", (0, 0), (-1, -1), 0.9, NAVY),
                                  ("VALIGN", (0, 0), (-1, -1), "TOP"),
                                  ("TOPPADDING", (0, 0), (-1, -1), 8)]))
        flow.append(sign)
        return flow

    doc = Doc(os.path.join(OUT_DIR, "التقرير-اليومي-%s.pdf" % date.isoformat()),
              title="التقرير الفني اليومي — %s" % date_text)
    story = cover()
    story.append(PageBreak())

    # ---------------- أولاً: جدول الكميات ----------------
    def section(bar_text, bg):
        t = Table([[p(bar_text, 9, True, TA_CENTER)]], colWidths=[page_w])
        t.setStyle(TableStyle([("BACKGROUND", (0, 0), (-1, -1), bg),
                               ("BOX", (0, 0), (-1, -1), GRID_LINE, GRID),
                               ("TOPPADDING", (0, 0), (-1, -1), 4),
                               ("BOTTOMPADDING", (0, 0), (-1, -1), 4)]))
        return t

    heads = ["م", "تفاصيل وبيانات البند", "الوحدة", "سعر الوحدة",
             "الكمية التعاقدية", "الكمية المنفذة سابقا", "الكمية المنفذة الحالية",
             "قيمة المنفذ حاليا", "الإجمالي الكلي للاعمال",
             "أجمالي قيمة الأعمال المنفذة", "نسبة الإنجاز للبند", "ملاحظات"]
    widths = [4, 58, 9, 16, 19, 19, 19, 18, 20, 22, 15, 18]
    total_w = sum(widths)
    colw = [page_w * 0.99 * w / total_w for w in widths]

    data = [[p(h, 7, True, TA_CENTER, "#FFFFFF") for h in heads]]
    for r in rows:
        data.append([p(c, 6.6, False, TA_CENTER) for c in r])
    data.append([p("", 7), p("اجمالي قيمة الأعمال المنجزة في المشروع", 7, True),
                 p("", 7), p("", 7), p("", 7), p("", 7), p("", 7),
                 p(money(totals["cur"]), 7, True), p(qty(totals["all_qty"]), 7, True),
                 p(money(totals["all_val"]), 7, True), p("", 7), p("", 7)])
    data.append([p("", 7), p("نسبة الإنجاز", 7, True),
                 p("", 7), p("", 7), p("", 7), p("", 7), p("", 7),
                 p(pct(totals["cur"] / contract_value * 100), 7, True),
                 p("", 7),
                 p(pct(totals["all_val"] / contract_value * 100), 7, True),
                 p("", 7), p("", 7)])

    boq = Table(data, colWidths=colw, repeatRows=1)
    st = [("GRID", (0, 0), (-1, -1), GRID_LINE, GRID),
          ("BACKGROUND", (0, 0), (-1, 0), NAVY),
          ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
          ("TOPPADDING", (0, 0), (-1, -1), 3),
          ("BOTTOMPADDING", (0, 0), (-1, -1), 3),
          ("LEFTPADDING", (0, 0), (-1, -1), 2),
          ("RIGHTPADDING", (0, 0), (-1, -1), 2)]
    for i in range(1, len(data)):
        if i % 2 == 0:
            st.append(("BACKGROUND", (0, i), (-1, i), colors.HexColor("#FBFCFE")))
    for i in (len(data) - 2, len(data) - 1):
        st.append(("BACKGROUND", (0, i), (-1, i), BEIGE))
    boq.setStyle(TableStyle(st))

    story.append(header("التقرير الفني اليومي و بيان العمالة والمعدات والمواد "
                        "والتقييم العام للأعمال المنجزة والأنشطة المرافقة لسير تنفيذ المشروع"))
    story.append(Spacer(1, 3 * mm))
    story.append(section("أولاً : ملخص بكميات الأعمال المنفذة ونسب الإنجاز لبنود المشروع :", YELLOW))
    story.append(boq)
    story.append(PageBreak())

    # ---------------- ثانياً: الأعمال التفصيلية ----------------
    story.append(header("التقرير الفني اليومي و بيان العمالة والمعدات والمواد "
                        "والتقييم العام للأعمال المنجزة والأنشطة المرافقة لسير تنفيذ المشروع"))
    story.append(Spacer(1, 3 * mm))
    story.append(section("ثانياً : ملخص بالأعمال التفصيلية المنفذة لبنود المشروع :", YELLOW))
    half = WORKS[:len(WORKS) // 2 + 1], WORKS[len(WORKS) // 2 + 1:]
    max_rows = max(len(half[0]), len(half[1]))
    wdata = [[p("م", 7.5, True, TA_CENTER, "#FFFFFF"),
              p("وصف العمل", 7.5, True, TA_CENTER, "#FFFFFF"),
              p("رقم البند", 7.5, True, TA_CENTER, "#FFFFFF")] * 2]
    for i in range(max_rows):
        row = []
        for h in half:
            if i < len(h):
                no, desc, ref = h[i]
                row += [p(str(no), 7), p(desc, 7, False, TA_RIGHT), p(ref, 7)]
            else:
                row += [p("", 7), p("", 7), p("", 7)]
        wdata.append(row)
    cw = [page_w * 0.06, page_w * 0.28, page_w * 0.16] * 2
    wt = Table(wdata, colWidths=cw, repeatRows=1)
    wt.setStyle(TableStyle([("GRID", (0, 0), (-1, -1), GRID_LINE, GRID),
                            ("BACKGROUND", (0, 0), (-1, 0), NAVY),
                            ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
                            ("TOPPADDING", (0, 0), (-1, -1), 4),
                            ("BOTTOMPADDING", (0, 0), (-1, -1), 4)]))
    story.append(wt)
    story.append(Spacer(1, 4 * mm))
    story.append(section("ملاحظات التقرير", BEIGE))
    notes = ("تم إنجاز الأعمال وفق المواصفات الفنية المعتمدة وبإشراف مباشر من "
             "مهندس المشروع. تم التأكد من مناسيب الطبقات واستلام الأعمال المنفذة "
             "في القطاع (ب). توجد ملاحظة على عدم بدء بند طلاء الشوارع لعدم "
             "توفر مادة الطلاء العاكس بالمخزن، وتم رفع طلب احتياج إلى إدارة "
             "المشتريات المركزية. المواد الموردة مطابقة للكميات الموضحة في "
             "البيان، ولا توجد إصابات أو حوادث خلال يوم العمل.")
    nt = Table([[p(notes, 8.5, False, TA_RIGHT)]], colWidths=[page_w])
    nt.setStyle(TableStyle([("BOX", (0, 0), (-1, -1), GRID_LINE, GRID),
                            ("TOPPADDING", (0, 0), (-1, -1), 8),
                            ("BOTTOMPADDING", (0, 0), (-1, -1), 8),
                            ("LEFTPADDING", (0, 0), (-1, -1), 8),
                            ("RIGHTPADDING", (0, 0), (-1, -1), 8)]))
    story += [nt, PageBreak()]

    # ---------------- العمالة والمعدات والمواد والمحروقات ----------------
    story.append(header("بيان العمالة والمعدات والمواد الموردة والمحروقات وأنشطة التنفيذ اليومية"))
    story.append(Spacer(1, 3 * mm))
    story.append(section("العماله والمعدات", BEIGE))
    labor = [[p("عدد العمالة / الكادر التنفيذي", 8, True), p("28", 8),
              p("عدد السائقين", 8, True), p("6", 8)],
             [p("المعدات التي تم العمل بها", 8, True), p("4 معدات", 8),
              p("الكادر المشرف", 8, True), p("3", 8)],
             [p("مهندس مساح", 8, True), p("1", 8),
              p("ساعات العمل الفعلية", 8, True), p("9 ساعات", 8)]]
    lt = Table(labor, colWidths=[page_w * 0.28, page_w * 0.22] * 2)
    lt.setStyle(TableStyle([("GRID", (0, 0), (-1, -1), GRID_LINE, GRID),
                            ("BACKGROUND", (0, 0), (0, -1), LABEL),
                            ("BACKGROUND", (2, 0), (2, -1), LABEL),
                            ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
                            ("TOPPADDING", (0, 0), (-1, -1), 4),
                            ("BOTTOMPADDING", (0, 0), (-1, -1), 4)]))
    story += [lt, Spacer(1, 3 * mm)]

    equip = [["كود المعدة", "اسم المعدة", "ساعات العمل", "الديزل (لتر) — الحالي", "الديزل (لتر) — التراكمي", "الحالة"],
             ["EQ-101", "حفار (باك لودر)", "6.5", "48", "412", "تعمل"],
             ["EQ-204", "مدحلة (رصاصة)", "5.0", "35", "268", "تعمل"],
             ["EQ-317", "فارشة أسفلت", "4.5", "30", "196", "تعمل"],
             ["EQ-088", "قلاب 10 م3", "7.0", "42", "530", "تعمل"]]
    ed = [[p(c, 7.5, True, TA_CENTER, "#FFFFFF") for c in equip[0]]]
    for r in equip[1:]:
        ed.append([p(c, 7.5) for c in r])
    et = Table(ed, colWidths=[page_w * x for x in (0.11, 0.27, 0.14, 0.18, 0.19, 0.11)],
               repeatRows=1)
    et.setStyle(TableStyle([("GRID", (0, 0), (-1, -1), GRID_LINE, GRID),
                            ("BACKGROUND", (0, 0), (-1, 0), NAVY),
                            ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
                            ("TOPPADDING", (0, 0), (-1, -1), 4),
                            ("BOTTOMPADDING", (0, 0), (-1, -1), 4)]))
    story += [et, Spacer(1, 4 * mm)]

    story.append(section("المواد الموردة مخزنياً ومصروفاتها (يومية - سابقة - تراكمية) والمتبقي", YELLOW))
    mats = [["اسم المادة", "الوحدة", "المورد اليومي", "المصروف اليومي",
             "المصروف السابق", "المصروف التراكمي", "المتبقي بالمخزن"],
            ["أسمنت", "كيس", "600", "480", "5,200", "5,680", "1,320"],
            ["حديد تسليح 12 مم", "طن", "4", "3", "26", "29", "7"],
            ["رمل (رملة)", "م3", "80", "64", "610", "674", "86"],
            ["حصى (زبدة) 20 مم", "م3", "95", "78", "710", "788", "112"],
            ["بلاط انترلوك", "م2", "180", "180", "1,260", "1,440", "540"]]
    md = [[p(c, 7.5, True, TA_CENTER, "#FFFFFF") for c in mats[0]]]
    for r in mats[1:]:
        md.append([p(c, 7.5) for c in r])
    mt = Table(md, colWidths=[page_w * 0.24] + [page_w * 0.126] * 6, repeatRows=1)
    mt.setStyle(TableStyle([("GRID", (0, 0), (-1, -1), GRID_LINE, GRID),
                            ("BACKGROUND", (0, 0), (-1, 0), NAVY),
                            ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
                            ("TOPPADDING", (0, 0), (-1, -1), 4),
                            ("BOTTOMPADDING", (0, 0), (-1, -1), 4)]))
    story += [mt, Spacer(1, 4 * mm), PageBreak()]

    story.append(header("بيان العمالة والمعدات والمواد الموردة والمحروقات وأنشطة التنفيذ اليومية"))
    story.append(Spacer(1, 3 * mm))
    story.append(section("بيان كميات المحروقات (الديزل - لتر): السابقة والحالية والتراكمية لجميع المعدات", YELLOW))
    fuel = [["كود المعدة", "اسم المعدة", "السابقة", "الحالية", "التراكمية"],
            ["EQ-101", "حفار (باك لودر)", "364", "48", "412"],
            ["EQ-204", "مدحلة (رصاصة)", "233", "35", "268"],
            ["EQ-317", "فارشة أسفلت", "166", "30", "196"],
            ["EQ-088", "قلاب 10 م3", "488", "42", "530"]]
    fd = [[p(c, 7.5, True, TA_CENTER, "#FFFFFF") for c in fuel[0]]]
    for r in fuel[1:]:
        fd.append([p(c, 7.5) for c in r])
    fd.append([p("الإجمالي", 7.5, True), p("", 7.5), p("1,251", 7.5, True),
               p("155", 7.5, True), p("1,406", 7.5, True)])
    ft = Table(fd, colWidths=[page_w * 0.14, page_w * 0.38, page_w * 0.16,
                              page_w * 0.16, page_w * 0.16], repeatRows=1)
    ft.setStyle(TableStyle([("GRID", (0, 0), (-1, -1), GRID_LINE, GRID),
                            ("BACKGROUND", (0, 0), (-1, 0), NAVY),
                            ("BACKGROUND", (0, -1), (-1, -1), BEIGE),
                            ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
                            ("TOPPADDING", (0, 0), (-1, -1), 4),
                            ("BOTTOMPADDING", (0, 0), (-1, -1), 4)]))
    story += [ft, Spacer(1, 4 * mm)]

    story.append(section("اسماء العمالين في الموقع وساعات العمل", GREENB))
    workers = [["م", "اسم العامل", "المهنة", "المعدة المسندة", "ساعات العمل"],
               ["1", "عبدالله محمد صالح", "مشرف موقع", "—", "9"],
               ["2", "سالم أحمد الحميري", "مساح", "—", "8"],
               ["3", "فهد ناصر العمري", "مشغل حفار", "EQ-101", "6.5"],
               ["4", "محمد عبده الزبيري", "مشغل مدحلة", "EQ-204", "5"],
               ["5", "علي حسين الشامي", "عامل أسفلت", "EQ-317", "4.5"],
               ["6", "ياسر قائد المقطري", "سائق قلاب", "EQ-088", "7"],
               ["7", "أمين علي الجرموزي", "عامل بناء", "—", "8"],
               ["8", "طه يحيى الصنعاني", "عامل بناء", "—", "8"]]
    wd = [[p(c, 7.5, True, TA_CENTER, "#FFFFFF") for c in workers[0]]]
    for r in workers[1:]:
        wd.append([p(c, 7.5) for c in r])
    wkt = Table(wd, colWidths=[page_w * x for x in (0.06, 0.32, 0.26, 0.20, 0.16)],
                repeatRows=1)
    wkt.setStyle(TableStyle([("GRID", (0, 0), (-1, -1), GRID_LINE, GRID),
                             ("BACKGROUND", (0, 0), (-1, 0), NAVY),
                             ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
                             ("TOPPADDING", (0, 0), (-1, -1), 4),
                             ("BOTTOMPADDING", (0, 0), (-1, -1), 4)]))
    story += [wkt, Spacer(1, 5 * mm)]

    story.append(section("صور فوتوغرافية توضح الأعمال المنفذة في الموقع", YELLOW))
    ph = Table([[p("صورة (1): أعمال فرش طبقة الأساس — القطاع (ب)", 8, False, TA_CENTER),
                 p("صورة (2): تنفيذ طبقة الأسفلت الناعم 5 سم", 8, False, TA_CENTER)],
                [p("…………………………………………", 9, False, TA_CENTER),
                 p("…………………………………………", 9, False, TA_CENTER)]],
               colWidths=[page_w / 2] * 2, rowHeights=[34 * mm, 8 * mm])
    ph.setStyle(TableStyle([("GRID", (0, 0), (-1, -1), GRID_LINE, GRID),
                            ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
                            ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#F7F8FA"))]))
    story.append(ph)

    doc.build(story)
    return doc.filename


if __name__ == "__main__":
    arg = sys.argv[1] if len(sys.argv) > 1 else datetime.date.today().isoformat()
    d = datetime.date.fromisoformat(arg)
    print("OK", build(d))
