#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
مُولّد «تقرير كم صرف وكم أنجز» — نسخة نموذج للعرض والمراجعة.

يحاكي مخرَج `lib/features/admin/admin_totals_report_pdf.dart` بنفس نموذج
«التقرير اليومي» حتى يمكن مراجعة الشكل قبل تشغيل التطبيق.

يُنتج:
  docs/تقرير-كم-صرف-وكم-انجز-نموذج.pdf

الاستخدام:
  python tools/build_admin_totals_report_pdf.py [YYYY-MM-DD]

ملاحظة: البيانات توضيحية؛ التطبيق يبنيها من Firestore.
"""
import datetime
import os
import sys

from reportlab.lib import colors
from reportlab.lib.pagesizes import A4
from reportlab.lib.units import mm
from reportlab.platypus import (BaseDocTemplate, Frame, Image, PageTemplate,
                                PageBreak, Spacer, Table, TableStyle)

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_daily_report_pdf as kit  # noqa: E402  (يُسجّل الخطوط والألوان)

ROOT = kit.ROOT
LOGO = kit.LOGO
EAGLE = os.path.join(ROOT, "assets/icon/yemen_republic_eagle.png")
OUT_DIR = kit.OUT_DIR

NAVY, BORDER, GRID = kit.NAVY, kit.BORDER, kit.GRID
BANNER, YELLOW, BEIGE, GREEN = kit.BANNER, kit.YELLOW, kit.BEIGE, kit.GREENB
LABEL, ORANGE = kit.LABEL, kit.ORANGE
p = kit.p
money, qty = kit.money, kit.qty
TA_CENTER, TA_RIGHT = kit.TA_CENTER, kit.TA_RIGHT

PAGE_W = A4[0] - 24 * mm


# ------------------------------------------------------------------ بيانات
PROJECTS = [
    ("A-1", "تأهيل وتحسين الطرق الداخلية — الجزيرة الوسطية", 268500000,
     182400000, 1250000, 830000, 0.68),
    ("B-2", "صيانة طريق السبعين — المرحلة الثانية", 96500000,
     41200000, 380000, 145000, 0.43),
]

ITEMS = [
    # رقم، المشروع، الوصف، الوحدة، سعر الوحدة، التعاقدية، سابق، حالي، قيمة اليوم،
    # التكلفة الفعلية، نسبة الإنجاز
    (1, "A-1", "أعمال الحفر وتهيئة الموقع للطبقة الأساسية", "م3", 3200, 4800, 3120, 210, 106500, 1036800, 69.4),
    (2, "A-1", "تنفيذ طبقة الأساس قراءة 20 سم مخلوطة", "م3", 14500, 1860, 1215, 96, 42000, 19002500, 70.5),
    (3, "A-1", "أعمال الأسفلت الناعم طبقة (5) سم", "م2", 12800, 14200, 9130, 980, 380000, 12940800, 71.2),
    (4, "A-1", "تنفيذ أرصفة جانبية ببلاط انترلوك", "م2", 9500, 2400, 1260, 180, 95000, 1368000, 60.0),
    (5, "B-2", "أعمال البردورات (بردورة خرسانية)", "م.ط", 4200, 3100, 1980, 240, 68000, 932400, 71.6),
    (6, "B-2", "أعمال تصريف مياه الأمطار (مواسير 400 مم)", "م.ط", 18500, 640, 380, 44, 22000, 784400, 66.3),
    (7, "B-2", "طلاء الشوارع بخطوط المرور العاكسة", "م2", 2100, 1850, 0, 0, 0, 0, 0.0),
]

CATEGORIES = [
    ("مواد خام", 5120000, 6800000),
    ("عمالة", 2140000, 2900000),
    ("معدات وتشغيل", 1680000, 2100000),
    ("نقل ومناولة", 640000, 820000),
    ("مصاريف أخرى", 320000, 410000),
    ("تكاليف غير مباشرة", 180000, 260000),
]

SOURCES = [
    ("سندات الصرف المالية", 4200000, 61200000, "من إدارة الحسابات — لا تُجمع مع تكاليف البنود."),
    ("صرف الديزل والصيانة", 410000, 11800000, "من إدارة الحركة والورشة — مصدر منفصل للمقارنة."),
]

WORKS = [
    ("استكمال أعمال الحفر وتهيئة الموقع في القطاع (ب)", "1"),
    ("فرش وتسوية طبقة الأساس قراءة 20 سم في القطاع (ب)", "2"),
    ("تنفيذ طبقة الأسفلت الناعم 5 سم في أول 280 م2", "3"),
    ("تركيب بلاط الانترلوك للأرصفة الجانبية جهة الشرق", "4"),
    ("صب بردورات خرسانية وضبط المنسوب على الشارع الرئيسي", "5"),
    ("تمديد مواسير التصريف وتنفيذ غرف التفتيش", "6"),
    ("أعمال القياس والرفع المساحي والنظافة العامة", "—"),
    ("متابعة توريد مادة الطلاء العاكس للمخزن المركزي", "7"),
]

WORKERS = [
    ("عبدالله محمد صالح", "مشرف موقع", "9"),
    ("سالم أحمد الحميري", "مساح", "8"),
    ("فهد ناصر العمري", "مشغل حفار", "6.5"),
    ("محمد عبده الزبيري", "مشغل مدحلة", "5"),
    ("علي حسين الشامي", "عامل أسفلت", "4.5"),
    ("ياسر قائد المقطري", "سائق قلاب", "7"),
]

MATERIALS = [
    ("أسمنت", "كيس", "120", "340", "220"),
    ("حديد تسليح 12 مم", "طن", "4", "18", "14"),
    ("بلاط انترلوك", "م2", "260", "1450", "1190"),
    ("مواسير 400 مم", "م.ط", "48", "210", "162"),
]

NOTES = (
    "تم تنفيذ الأعمال وفق المواصفات الفنية المعتمدة وبإشراف مباشر من مهندسي "
    "القطاع. لا توجد إصابات أو حوادث خلال يوم العمل. بند طلاء الشوارع لم يبدأ "
    "لعدم توفر مادة الطلاء العاكس، ورُفع طلب احتياج إلى إدارة المشتريات. "
    "المعدات العاملة: حفار، مدحلة، قلابان، وخلاطة مركزية."
)


# ------------------------------------------------------------------ أدوات
def bar(title, bg):
    t = Table([[p(title, 9, True)]], colWidths=[PAGE_W])
    t.setStyle(TableStyle([("BACKGROUND", (0, 0), (-1, -1), bg),
                           ("BOX", (0, 0), (-1, -1), kit.GRID_LINE, GRID),
                           ("TOPPADDING", (0, 0), (-1, -1), 4),
                           ("BOTTOMPADDING", (0, 0), (-1, -1), 4)]))
    return t


def tbl(heads, rows, widths, head_bg=NAVY, head_color="#FFFFFF",
        size=7, bold_last=False, align_right_cols=()):
    total = float(sum(widths))
    colw = [PAGE_W * 0.995 * w / total for w in widths]
    data = [[p(h, size, True, TA_CENTER, head_color) for h in heads]]
    for r in rows:
        data.append([p(c, size, False,
                       TA_RIGHT if i in align_right_cols else TA_CENTER)
                     for i, c in enumerate(r)])
    t = Table(data, colWidths=colw, repeatRows=1)
    st = [("GRID", (0, 0), (-1, -1), kit.GRID_LINE, GRID),
          ("BACKGROUND", (0, 0), (-1, 0), head_bg),
          ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
          ("TOPPADDING", (0, 0), (-1, -1), 3),
          ("BOTTOMPADDING", (0, 0), (-1, -1), 3),
          ("LEFTPADDING", (0, 0), (-1, -1), 2.5),
          ("RIGHTPADDING", (0, 0), (-1, -1), 2.5)]
    if bold_last:
        st += [("BACKGROUND", (0, len(data) - 1), (-1, len(data) - 1), BEIGE)]
    t.setStyle(TableStyle(st))
    return t


def note(text):
    t = Table([[p(text, 7.5, False, TA_RIGHT)]], colWidths=[PAGE_W])
    t.setStyle(TableStyle([("BOX", (0, 0), (-1, -1), kit.GRID_LINE, GRID),
                           ("TOPPADDING", (0, 0), (-1, -1), 6),
                           ("BOTTOMPADDING", (0, 0), (-1, -1), 6),
                           ("LEFTPADDING", (0, 0), (-1, -1), 6),
                           ("RIGHTPADDING", (0, 0), (-1, -1), 6)]))
    return t


def sign_boxes(prepared):
    half = (PAGE_W - 6 * mm) / 2
    cells = []
    for title, value in (("إعداد — المشرف الرئيسي", prepared),
                         ("اعتماد — مدير إدارة المشاريع", "")):
        inner = Table([[p(title, 8, True, TA_CENTER, NAVY)],
                       [p(value, 7.5, False, TA_CENTER)]],
                      colWidths=[half], rowHeights=[7 * mm, 9 * mm])
        inner.setStyle(TableStyle([("BOX", (0, 0), (-1, -1), 0.9, NAVY),
                                   ("VALIGN", (0, 0), (-1, -1), "MIDDLE")]))
        cells.append(inner)
    t = Table([[cells[0], cells[1]]], colWidths=[half, half])
    t.setStyle(TableStyle([("LEFTPADDING", (0, 0), (-1, -1), 0),
                           ("RIGHTPADDING", (0, 0), (-1, -1), 3)]))
    return t


# ------------------------------------------------------------------ البناء
def build(date, kind="both"):
    date_text = date.strftime("%Y/%m/%d")
    weekday = kit.WEEKDAYS[date.weekday()]
    hijri = kit.hijri(date)
    prepared = "%s  %s" % (date_text, datetime.datetime.now().strftime("%H:%M"))
    report_no = 7

    footer_title = {"both": "تقرير كم صرف وكم أنجز",
                    "spend": "تقرير كم صرف",
                    "progress": "تقرير كم أنجز"}[kind]

    def footer(canv, doc):
        canv.saveState()
        canv.setFont("Amiri", 7)
        canv.setFillColor(colors.HexColor("#596579"))
        canv.drawCentredString(A4[0] / 2, 8 * mm,
                               kit.ar(footer_title + " — صفحة %d" % doc.page))
        canv.restoreState()

    class Doc(BaseDocTemplate):
        def __init__(self, fn, **kw):
            super().__init__(fn, pagesize=A4, leftMargin=12 * mm,
                             rightMargin=12 * mm, topMargin=10 * mm,
                             bottomMargin=20 * mm, **kw)
            frame = Frame(self.leftMargin, self.bottomMargin, self.width,
                          self.height, id="n")
            self.addPageTemplates(
                [PageTemplate(id="p", frames=[frame], onPage=footer)])

    # ---------------- الترويسة (كالتقرير اليومي) ----------------
    def masthead():
        meta = [[p("اليوم :", 7.5, True), p(weekday, 7.5)],
                [p("التاريخ :", 7.5, True), p(date_text, 7.5)],
                [p("الموافق :", 7.5, True), p(hijri, 7.5)],
                [p("العدد :", 7.5, True), p("( %d )" % report_no, 7.5)]]
        meta_t = Table([[a, b] for a, b in meta],
                       colWidths=[PAGE_W * 0.13, PAGE_W * 0.20])
        meta_t.setStyle(TableStyle([
            ("GRID", (0, 0), (-1, -1), kit.GRID_LINE, GRID),
            ("BACKGROUND", (0, 0), (0, -1), LABEL),
            ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
            ("TOPPADDING", (0, 0), (-1, -1), 2.5),
            ("BOTTOMPADDING", (0, 0), (-1, -1), 2.5)]))
        state = [p("الجمهورية اليمنية", 10, True, TA_RIGHT, NAVY),
                 Spacer(1, 3),
                 p("محافظة أمانة العاصمة", 9, True, TA_RIGHT, NAVY),
                 Spacer(1, 3),
                 p("الوحدة التنفيذية لصيانة الطرق والأماكن العامة", 7.5,
                   False, TA_RIGHT)]
        eagle = Image(EAGLE, width=46, height=46) if os.path.exists(EAGLE) else \
            Image(LOGO, width=40, height=30)
        top = Table([[state, eagle, meta_t]],
                    colWidths=[PAGE_W * 0.30, PAGE_W * 0.22, PAGE_W * 0.46])
        top.setStyle(TableStyle([("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
                                 ("ALIGN", (1, 0), (1, 0), "CENTER"),
                                 ("BOX", (0, 0), (-1, -1), 0.8, BORDER),
                                 ("LEFTPADDING", (0, 0), (-1, -1), 5),
                                 ("RIGHTPADDING", (0, 0), (-1, -1), 5),
                                 ("TOPPADDING", (0, 0), (-1, -1), 5),
                                 ("BOTTOMPADDING", (0, 0), (-1, -1), 5)]))
        return top

    def page_header(banner):
        return [masthead(), Spacer(1, 2 * mm), bar(banner, BANNER),
                Spacer(1, 2 * mm)]

    # ---------------- الغلاف ----------------
    def cover(kind="both"):
        flow = [masthead(), Spacer(1, 10 * mm)]
        scope = Table([[p("نطاق التقرير", 8, True, TA_CENTER, NAVY),
                        p("كل المشاريع (2) — عدد البنود 7", 8)]],
                      colWidths=[PAGE_W * 0.22, PAGE_W * 0.78])
        scope.setStyle(TableStyle([("GRID", (0, 0), (-1, -1), kit.GRID_LINE, GRID),
                                   ("BACKGROUND", (0, 0), (0, 0), LABEL),
                                   ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
                                   ("TOPPADDING", (0, 0), (-1, -1), 4),
                                   ("BOTTOMPADDING", (0, 0), (-1, -1), 4)]))
        pill_text = {"both": "تقرير كم صرف وكم أنجز",
                     "spend": "تقرير كم صرف",
                     "progress": "تقرير كم أنجز"}[kind]
        pill = Table([[p(pill_text, 14, True, TA_CENTER, "#FFFFFF")]],
                     colWidths=[78 * mm], hAlign="CENTER")
        pill.setStyle(TableStyle([("BACKGROUND", (0, 0), (-1, -1), NAVY),
                                  ("TOPPADDING", (0, 0), (-1, -1), 7),
                                  ("BOTTOMPADDING", (0, 0), (-1, -1), 7)]))
        flow += [scope, Spacer(1, 14 * mm), pill, Spacer(1, 10 * mm)]
        if os.path.exists(LOGO):
            flow.append(Image(LOGO, width=120, height=84, hAlign="CENTER"))
        flow += [Spacer(1, 8 * mm),
                 p("الوحدة التنفيذية لصيانة الطرق والأماكن العامة", 15, True,
                   TA_CENTER, NAVY),
                 Spacer(1, 3 * mm),
                 p("محافظة أمانة العاصمة", 13, True, TA_CENTER, ORANGE),
                 Spacer(1, 26 * mm),
                 sign_boxes(prepared)]
        return flow

    # ---------------- أولاً: كم صرف ----------------
    spend_rows = [
        ("صافي حركة تكلفة المشرف اليوم (%s)" % date_text, money(1630000)),
        ("التكاليف الفعلية المسجلة على البنود (تراكمي)", money(223600000)),
        ("أثر تعديل الأسعار في اليوم (منفصل — ليس صرفًا)", money(48000)),
        ("قيمة المنفذ اليوم حسب أسعار العقد", money(975000)),
        ("قيمة الأعمال المنفذة حسب أسعار العقد (تراكمي)", money(153200000)),
        ("التكلفة التقديرية المخططة للبنود (للمقارنة)", money(246800000)),
        ("نسبة الصرف من المخطط", "%.2f%%" % (223600000 / 246800000 * 100)),
    ]
    cat_rows = [(n, money(a), money(pl),
                 "%.2f%%" % (a / pl * 100) if pl else "—")
                for n, a, pl in CATEGORIES]
    cat_rows.append(("الإجمالي", money(sum(c[1] for c in CATEGORIES)),
                     money(sum(c[2] for c in CATEGORIES)),
                     "%.2f%%" % (sum(c[1] for c in CATEGORIES) /
                                 sum(c[2] for c in CATEGORIES) * 100)))
    src_rows = [(n, money(d), money(c), nt) for n, d, c, nt in SOURCES]

    # ---------------- ثانياً: كم أنجز ----------------
    progress_rows = [
        ("عدد المشاريع", "2"),
        ("عدد البنود / المكتملة", "7 / 0"),
        ("نسبة الإنجاز الإجمالية بالكميات (الوحدات المتماثلة)", "69.85%"),
        ("نسبة الإنجاز لوحدة «م3»", "70.02%"),
        ("نسبة الإنجاز لوحدة «م2»", "70.36%"),
        ("نسبة الإنجاز لوحدة «م.ط»", "69.09%"),
        ("نسبة الإنجاز بالقيمة حسب العقد", "57.03%"),
        ("تقارير الموقع المحفوظة في اليوم", "2"),
    ]
    item_rows = []
    for (no, code, desc, unit, price, contract, prev, cur, cur_val, actual,
         ach) in ITEMS:
        item_rows.append((str(no), code, desc, unit, money(price), qty(contract),
                          qty(prev), qty(cur), qty(prev + cur),
                          "—" if not cur_val else money(cur_val),
                          "—" if not actual else money(actual),
                          "%.2f%%" % ach))
    item_rows.append(("", "الإجمالي", "", "", "", "", "", "", "", money(975000),
                      money(223600000), "69.85%"))

    # ---------------- البيان اليومي ----------------
    half = (len(WORKS) + 1) // 2
    work_rows = []
    for i in range(half):
        left = WORKS[i]
        right = WORKS[i + half] if i + half < len(WORKS) else ("", "")
        work_rows.append((str(i + 1), left[0], left[1],
                          str(i + half + 1) if right[0] else "", right[0], right[1]))

    labor_rows = [
        ("عدد العمالة / الكادر التنفيذي", "18", "عدد السائقين", "4"),
        ("الكادر المشرف", "3", "مهندس مساح", "1"),
        ("المعدات التي تم العمل بها", "5", "تقارير الموقع المحفوظة", "2"),
    ]
    fuel_rows = [("حفار", "2400", "2680", "280"), ("مدحلة", "1150", "1230", "80"),
                 ("قلاب 1", "860", "940", "80"), ("خلاطة مركزية", "430", "505", "75")]
    worker_rows = [(str(i + 1), n, prof, h) for i, (n, prof, h) in enumerate(WORKERS)]
    material_rows = [(n, u, money(float(s)), money(float(us)), money(float(rem)))
                     for (n, u, s, us, rem) in MATERIALS]
    project_rows = [(code, name, money(contract), money(actual), money(day),
                     money(value), "%.2f%%" % (ach * 100))
                    for (code, name, contract, actual, day, value, ach) in PROJECTS]

    banner_spend = "التقرير التفصيلي لحركة الصرف اليومي والرصيد التراكمي ومقارنة المخطط"
    banner_progress = ("بيان كميات الأعمال المنفذة ونسب الإنجاز لبنود المشاريع")
    banner_daily = "بيان العمالة والمعدات والمواد الموردة والمحروقات من التقارير اليومية"

    show_spend = kind in ("both", "spend")
    show_progress = kind in ("both", "progress")
    both = kind == "both"

    story = cover(kind) + [PageBreak()]

    # ---------------- أولاً: كم صرف ----------------
    if show_spend:
        story += page_header(banner_spend)
        story.append(bar(("أولاً : " if both else "")
                         + "كم صرف المشروع — حركة الصرف اليومي والرصيد التراكمي",
                         YELLOW))
        story.append(Spacer(1, 2 * mm))
        story.append(tbl(["البيان", "القيمة (ريال)"], spend_rows, [68, 32],
                         head_bg=LABEL, head_color="#000000"))
        story.append(Spacer(1, 4 * mm))
        story.append(bar("تفصيل التكاليف الفعلية على أقسام التكلفة الستة", BEIGE))
        story.append(Spacer(1, 2 * mm))
        story.append(tbl(["قسم التكلفة", "الفعلي (ريال)", "المخطط (ريال)", "النسبة"],
                         cat_rows, [46, 20, 20, 14], bold_last=True))
        story.append(Spacer(1, 4 * mm))
        story.append(bar("مصادر الصرف المستقلة (للمقارنة — لا تُجمع مع تكاليف البنود)",
                         GREEN))
        story.append(Spacer(1, 2 * mm))
        story.append(tbl(["مصدر الصرف المستقل", "اليوم (ريال)", "التراكمي (ريال)",
                          "ملاحظة"],
                         src_rows, [26, 15, 16, 43], align_right_cols=(3,)))
        story.append(Spacer(1, 3 * mm))
        story.append(note("الصرف التراكمي = التكاليف الفعلية المسجلة على البنود + "
                          "التكاليف المحملة. حركة اليوم من تسجيلات المشرف على البنود، "
                          "وأثر تعديل الأسعار ليس صرفًا جديدًا. سندات الصرف والديزل "
                          "والصيانة مصادر مستقلة تُعرض للمقارنة ولا تُجمع مع تكاليف "
                          "البنود لتفادي الازدواج."))
        story.append(PageBreak())

    # ---------------- ثانياً: كم أنجز ----------------
    if show_progress:
        story += page_header(banner_progress)
        story.append(bar(("ثانياً : " if both else "")
                         + "كم أنجز المشروع — كمية الأعمال المنفذة ونسب الإنجاز",
                         YELLOW))
        story.append(Spacer(1, 2 * mm))
        story.append(tbl(["البيان", "القيمة"], progress_rows, [72, 28],
                         head_bg=LABEL, head_color="#000000"))
        story.append(Spacer(1, 4 * mm))
        story.append(tbl(["م", "المشروع", "تفاصيل وبيانات البند", "الوحدة",
                          "سعر الوحدة", "الكمية التعاقدية", "المنفذ سابقًا",
                          "المنفذ حاليًا", "الإجمالي الكلي", "صافي التكلفة اليوم",
                          "إجمالي التكلفة الفعلية", "نسبة الإنجاز"],
                         item_rows,
                         [3, 8, 30, 6, 9, 10, 9, 9, 9, 12, 13, 8],
                         size=6.2, align_right_cols=(2,)))
        story.append(PageBreak())

        story += page_header(banner_daily)
        story.append(bar("ملخص بالأعمال التفصيلية المنفذة اليوم", YELLOW))
        story.append(Spacer(1, 2 * mm))
        story.append(tbl(["م", "وصف العمل", "رقم البند"] * 2, work_rows,
                         [4, 40, 9, 4, 40, 9], size=6.8,
                         align_right_cols=(1, 4)))
        story.append(Spacer(1, 4 * mm))
        story.append(bar("أعداد العمالة والمعدات وتقارير اليوم", BEIGE))
        story.append(Spacer(1, 2 * mm))
        story.append(tbl(["البيان", "العدد", "البيان", "العدد"], labor_rows,
                         [38, 12, 38, 12], head_bg=LABEL, head_color="#000000"))
        story.append(Spacer(1, 4 * mm))
        story.append(bar("بيان كميات المحروقات (الديزل — لتر)", YELLOW))
        story.append(Spacer(1, 2 * mm))
        story.append(tbl(["المعدة", "السابقة (لتر)", "الحالية (لتر)",
                          "التراكمية (لتر)"],
                         fuel_rows, [40, 20, 20, 20], head_bg=LABEL,
                         head_color="#000000"))
        story.append(Spacer(1, 4 * mm))
        story.append(tbl(["م", "اسم العامل", "المهنة", "ساعات العمل"], worker_rows,
                         [6, 46, 30, 18], head_bg=LABEL, head_color="#000000"))
        story.append(Spacer(1, 4 * mm))
        story.append(tbl(["المادة", "الوحدة", "المورد", "المستهلك", "المتبقي"],
                         material_rows, [36, 12, 17, 17, 18], head_bg=LABEL,
                         head_color="#000000"))
        story.append(PageBreak())

    # ---------------- ملخص المشاريع + الملاحظات ----------------
    story += page_header(
        ("ملخص الصرف والإنجاز لكل مشروع والملاحظات العامة" if both
         else "ملخص الصرف لكل مشروع والملاحظات العامة" if show_spend
         else "ملخص الإنجاز لكل مشروع والملاحظات العامة"))
    story.append(bar(("ملخص الصرف والإنجاز لكل مشروع" if both
                      else "ملخص الصرف لكل مشروع" if show_spend
                      else "ملخص الإنجاز لكل مشروع"), GREEN))
    story.append(Spacer(1, 2 * mm))
    if both:
        story.append(tbl(["المشروع", "قيمة العقد", "التكلفة الفعلية التراكمية",
                          "حركة الصرف اليوم", "قيمة المنفذ اليوم", "نسبة الإنجاز"],
                         project_rows, [30, 16, 16, 14, 12, 12],
                         size=6.8, align_right_cols=(0,)))
    elif show_spend:
        story.append(tbl(["المشروع", "قيمة العقد", "التكلفة الفعلية التراكمية",
                          "حركة الصرف اليوم"],
                         [[r[0], r[1], r[2], r[3]] for r in project_rows],
                         [34, 20, 24, 22], size=6.8, align_right_cols=(0,)))
    else:
        story.append(tbl(["المشروع", "قيمة العقد", "قيمة المنفذ اليوم",
                          "نسبة الإنجاز"],
                         [[r[0], r[1], r[4], r[5]] for r in project_rows],
                         [34, 20, 22, 24], size=6.8, align_right_cols=(0,)))
    story.append(Spacer(1, 5 * mm))
    story.append(bar("ملاحظات التقرير", BEIGE))
    story.append(Spacer(1, 2 * mm))
    story.append(note(NOTES))
    story.append(Spacer(1, 14 * mm))
    story.append(sign_boxes(prepared))

    names = {
        "both": "تقرير-كم-صرف-وكم-انجز-نموذج.pdf",
        "spend": "تقرير-كم-صرف-نموذج.pdf",
        "progress": "تقرير-كم-انجز-نموذج.pdf",
    }
    titles = {
        "both": "تقرير كم صرف وكم أنجز",
        "spend": "تقرير كم صرف",
        "progress": "تقرير كم أنجز",
    }
    out = os.path.join(OUT_DIR, names[kind])
    doc = Doc(out, title="%s — %s" % (titles[kind], date_text))
    doc.build(story)
    return out


if __name__ == "__main__":
    arg = sys.argv[1] if len(sys.argv) > 1 else datetime.date.today().isoformat()
    choice = sys.argv[2] if len(sys.argv) > 2 else "both"
    print("OK", build(datetime.date.fromisoformat(arg), choice))
