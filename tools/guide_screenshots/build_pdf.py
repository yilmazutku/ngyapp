import argparse
import json
import os
import shutil
import sys
from datetime import date, datetime, timedelta
from io import BytesIO

from PIL import Image
from reportlab.lib import colors
from reportlab.lib.colors import HexColor
from reportlab.lib.enums import TA_CENTER
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import mm
from reportlab.lib.utils import ImageReader
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.pdfmetrics import registerFontFamily
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import (
    BaseDocTemplate,
    CondPageBreak,
    Flowable,
    Frame,
    KeepTogether,
    NextPageTemplate,
    PageBreak,
    PageTemplate,
    Paragraph,
    Spacer,
    Table,
    TableStyle,
)
from reportlab.platypus.tableofcontents import TableOfContents

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
DEFAULT_SHOTS = os.path.join(ROOT, 'build', 'guide_screenshots')
DEFAULT_OUT_DIR = os.path.join(ROOT, 'docs', 'kilavuz')

PAGE_W, PAGE_H = A4
MARGIN_X = 17 * mm
MARGIN_TOP = 20 * mm
MARGIN_BOTTOM = 17 * mm
CONTENT_W = PAGE_W - 2 * MARGIN_X
COVER_BAND = 100 * mm
BANNER = 36 * mm

PURPLE = HexColor('#A16AEC')
BAND = HexColor('#7B4BD1')
DEEP = HexColor('#4A2390')
INK = HexColor('#1E1A2B')
MUTED = HexColor('#5E5870')
ACCENT = HexColor('#F4511E')
LIGHT = HexColor('#F5F0FD')
LINE = HexColor('#DCD3EE')
NOTE_BG = HexColor('#FFF8E1')
NOTE_LINE = HexColor('#F2D98A')
WAIT = '#5E35B1'
PASSED = '#E65100'

MAX_SCALE = 0.62
DIALOG_SCALE = 0.55
MAX_DPI = 200
BADGE_R = 8.2

MONTHS = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz',
          'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık']
LOCATIVE = ['ta', 'ta', 'ta', 'da', 'ta', 'da', 'da', 'ta', 'de', 'de', 'da',
            'ta']


def material_fonts_dir():
    roots = []
    if os.environ.get('FLUTTER_ROOT'):
        roots.append(os.environ['FLUTTER_ROOT'])
    flutter = shutil.which('flutter')
    if flutter:
        roots.append(
            os.path.dirname(os.path.dirname(os.path.realpath(flutter))))
    roots.append('/root/flutter')
    for root in roots:
        folder = os.path.join(root, 'bin', 'cache', 'artifacts',
                              'material_fonts')
        if os.path.isfile(os.path.join(folder, 'Roboto-Regular.ttf')):
            return folder
    sys.exit('Roboto yazı tipi bulunamadı; FLUTTER_ROOT ortam değişkenini '
             'ayarlayın.')


def register_fonts():
    folder = material_fonts_dir()
    for name, file in [
        ('Roboto', 'Roboto-Regular.ttf'),
        ('Roboto-Bold', 'Roboto-Bold.ttf'),
        ('Roboto-Italic', 'Roboto-Italic.ttf'),
        ('Roboto-BoldItalic', 'Roboto-BoldItalic.ttf'),
        ('Roboto-Medium', 'Roboto-Medium.ttf'),
    ]:
        pdfmetrics.registerFont(TTFont(name, os.path.join(folder, file)))
    registerFontFamily('Roboto', normal='Roboto', bold='Roboto-Bold',
                       italic='Roboto-Italic', boldItalic='Roboto-BoldItalic')


def style(name, **kw):
    base = dict(fontName='Roboto', fontSize=10, leading=14.2, textColor=INK)
    base.update(kw)
    return ParagraphStyle(name, **base)


STYLES = {
    'body': style('body', spaceAfter=5),
    'small': style('small', fontSize=8.8, leading=12.2, textColor=MUTED),
    'legend': style('legend', fontSize=9.6, leading=13.4),
    'bullet': style('bullet', leftIndent=12, bulletIndent=2, spaceAfter=3.5),
    'h1': style('h1', fontName='Roboto-Bold', fontSize=17, leading=21,
                textColor=DEEP, spaceBefore=4, spaceAfter=8),
    'part': style('part', fontName='Roboto-Bold', fontSize=11, leading=14,
                  textColor=PURPLE, spaceAfter=2),
    'h2': style('h2', fontName='Roboto-Bold', fontSize=12, leading=15.5,
                spaceBefore=12, spaceAfter=4),
    'cell': style('cell', fontSize=9, leading=12.4),
    'cellhead': style('cellhead', fontName='Roboto-Bold', fontSize=9,
                      leading=12, textColor=colors.white),
    'card_title': style('card_title', fontName='Roboto-Bold', fontSize=12.5,
                        leading=16, textColor=DEEP, spaceAfter=4),
    'card': style('card', fontSize=9.6, leading=13.6),
    'faq_q': style('faq_q', fontName='Roboto-Bold', fontSize=10.4,
                   leading=14, textColor=DEEP, spaceBefore=8, spaceAfter=2),
    'toc0': style('toc0', fontName='Roboto-Medium', fontSize=10.5,
                  leading=17, leftIndent=0),
    'center_small': style('center_small', fontSize=8.8, leading=12,
                          textColor=MUTED, alignment=TA_CENTER),
    'step': style('step', fontName='Roboto-Bold', fontSize=13.5, leading=17,
                  textColor=DEEP, spaceBefore=6, spaceAfter=5),
    'group': style('group', fontName='Roboto-Bold', fontSize=12.5,
                   leading=16, textColor=DEEP, spaceBefore=8, spaceAfter=6),
    'case_title': style('case_title', fontName='Roboto-Bold',
                        fontSize=10.8, leading=14, textColor=DEEP),
    'case': style('case', fontSize=9.5, leading=13.3, leftIndent=11,
                  bulletIndent=1, spaceAfter=2.5),
    'example': style('example', fontSize=9.2, leading=12.8, textColor=MUTED,
                     spaceBefore=2),
    'caption': style('caption', fontSize=8.4, leading=11, textColor=MUTED,
                     alignment=TA_CENTER, spaceBefore=3),
}


class Dates:
    def __init__(self, today):
        self.today = today

    def at(self, offset):
        return self.today + timedelta(days=offset)

    @staticmethod
    def long(value):
        return '%02d %s %d' % (value.day, MONTHS[value.month - 1], value.year)

    @staticmethod
    def numeric(value):
        return '%02d.%02d.%d' % (value.day, value.month, value.year)

    @staticmethod
    def short(value):
        return '%02d %s' % (value.day, MONTHS[value.month - 1])

    @staticmethod
    def on(value):
        return '%s\'%s' % (Dates.short(value), LOCATIVE[value.month - 1])


def read_today(shots_dir):
    days = set()
    for file in sorted(os.listdir(shots_dir)):
        if file.endswith('.json'):
            with open(os.path.join(shots_dir, file), encoding='utf-8') as f:
                days.add(json.load(f).get('today'))
    if len(days) > 1:
        sys.exit('Ekran görüntüleri farklı günlerde alınmış (%s); hepsini tek '
                 'seferde yeniden üretin.' % ', '.join(sorted(map(str, days))))
    today = days.pop() if days else None
    if not today:
        return date.today()
    return datetime.strptime(today, '%Y-%m-%d').date()


def draw_badge(canvas, cx, cy, label, r=BADGE_R, color=ACCENT):
    canvas.saveState()
    canvas.setFillColor(colors.white)
    canvas.circle(cx, cy, r + 1.5, stroke=0, fill=1)
    canvas.setFillColor(color)
    canvas.circle(cx, cy, r, stroke=0, fill=1)
    canvas.setFillColor(colors.white)
    canvas.setFont('Roboto-Bold', r * 1.18)
    canvas.drawCentredString(cx, cy - r * 0.42, label)
    canvas.restoreState()


class Badge(Flowable):
    def __init__(self, label, r=BADGE_R - 0.6, color=ACCENT):
        super().__init__()
        self.label = label
        self.r = r
        self.color = color

    def wrap(self, available_width, available_height):
        return 2 * self.r + 4, 2 * self.r + 2

    def draw(self):
        draw_badge(self.canv, self.r + 2, self.r + 0.5, self.label, self.r,
                   self.color)


class Shot(Flowable):
    def __init__(self, shots_dir, name, crop=None, pad=12, max_w=CONTENT_W,
                 max_h=400, max_scale=MAX_SCALE, show_marks=True,
                 badges=None, label_offset=0, tight=(), keys=None):
        super().__init__()
        self.show_marks = show_marks
        self.badges = badges or {}
        self.tight = set(tight)
        self.label_offset = label_offset
        path = os.path.join(shots_dir, name)
        with open(path + '.json', encoding='utf-8') as f:
            meta = json.load(f)
        width, height = meta['width'], meta['height']
        if crop is None:
            focus = meta.get('focus')
            if focus:
                crop = [max(0, focus[0] - pad), max(0, focus[1] - pad),
                        min(width, focus[2] + pad), min(height, focus[3] + pad)]
            else:
                crop = [0, 0, width, height]
        self.name = name
        crop_w, crop_h = crop[2] - crop[0], crop[3] - crop[1]
        self.scale = min(max_w / crop_w, max_h / crop_h, max_scale)
        self.width = crop_w * self.scale
        self.height = crop_h * self.scale
        self.marks = {}
        if not show_marks:
            shown = []
        elif keys:
            shown = list(keys)
        else:
            shown = sorted(meta['marks'], key=int)
        self.order = {key: index + 1 for index, key in enumerate(shown)}
        for key in shown:
            left, top, right, bottom = meta['marks'][key]
            if (left < crop[0] - 1 or top < crop[1] - 1 or
                    right > crop[2] + 1 or bottom > crop[3] + 1):
                raise ValueError('%s: %s işareti kırpılan alanın dışında' %
                                 (name, key))
            self.marks[key] = [(left - crop[0]) * self.scale,
                               (top - crop[1]) * self.scale,
                               (right - crop[0]) * self.scale,
                               (bottom - crop[1]) * self.scale]
        ratio = meta['ratio']
        image = Image.open(path + '.png').convert('RGB')
        image = image.crop(tuple(int(round(v * ratio)) for v in crop))
        max_px = int(self.width / 72 * MAX_DPI)
        if image.width > max_px:
            image = image.resize(
                (max_px, int(round(image.height * max_px / image.width))),
                Image.LANCZOS)
        image = image.quantize(colors=256, method=Image.Quantize.MEDIANCUT,
                               dither=Image.Dither.NONE)
        buffer = BytesIO()
        image.save(buffer, 'PNG', optimize=True)
        buffer.seek(0)
        self.image = ImageReader(buffer)

    def label(self, key):
        return str(self.order[key] + self.label_offset)

    @property
    def labels(self):
        return {self.label(key) for key in self.marks}

    def wrap(self, available_width, available_height):
        return self.width, self.height

    def draw(self):
        canvas = self.canv
        w, h = self.width, self.height
        canvas.saveState()
        path = canvas.beginPath()
        path.roundRect(0, 0, w, h, 5)
        canvas.clipPath(path, stroke=0, fill=0)
        canvas.drawImage(self.image, 0, 0, w, h)
        canvas.restoreState()
        canvas.saveState()
        canvas.setStrokeColor(LINE)
        canvas.setLineWidth(0.8)
        canvas.roundRect(0, 0, w, h, 5, stroke=1, fill=0)
        canvas.restoreState()
        if not self.show_marks:
            return
        canvas.saveState()
        boxes = []
        for key in self.order:
            left, top, right, bottom = self.marks[key]
            pad_y = 1.2 if key in self.tight else 3
            x0 = max(1.2, left - 3)
            x1 = min(w - 1.2, right + 3)
            y0 = max(1.2, h - bottom - pad_y)
            y1 = min(h - 1.2, h - top + pad_y)
            canvas.setStrokeColor(ACCENT)
            canvas.setLineWidth(1.8)
            canvas.roundRect(x0, y0, x1 - x0, y1 - y0, 3.5, stroke=1, fill=0)
            boxes.append((key, x0, y0, x1, y1))
        canvas.restoreState()
        r = BADGE_R
        for key, x0, y0, x1, y1 in boxes:
            if self.badges.get(key) == 'right':
                cx, cy = x1 + r + 2.5, (y0 + y1) / 2
            else:
                cx, cy = x0 - 2, y1 + 2
            cx = min(max(cx, r + 2), w - r - 2)
            cy = min(max(cy, r + 2), h - r - 2)
            draw_badge(canvas, cx, cy, self.label(key), r)


def legend(marks, width):
    rows = [[Badge(key), Paragraph(text, STYLES['legend'])]
            for key, text in marks]
    table = Table(rows, colWidths=[2 * BADGE_R + 6, width - 2 * BADGE_R - 6])
    table.setStyle(TableStyle([
        ('VALIGN', (0, 0), (-1, -1), 'TOP'),
        ('LEFTPADDING', (0, 0), (-1, -1), 0),
        ('RIGHTPADDING', (0, 0), (-1, -1), 0),
        ('TOPPADDING', (0, 0), (-1, -1), 2.5),
        ('BOTTOMPADDING', (0, 0), (-1, -1), 2.5),
        ('TOPPADDING', (1, 0), (1, -1), 3.2),
    ]))
    return table


def grid_table(head, rows, widths, padding=5):
    table = Table([[Paragraph(text, STYLES['cellhead']) for text in head]] +
                  [[Paragraph(text, STYLES['cell']) for text in row]
                   for row in rows],
                  colWidths=[CONTENT_W * width for width in widths],
                  repeatRows=1)
    table.setStyle(TableStyle([
        ('BACKGROUND', (0, 0), (-1, 0), DEEP),
        ('ROWBACKGROUNDS', (0, 1), (-1, -1), [colors.white, LIGHT]),
        ('BOX', (0, 0), (-1, -1), 0.8, LINE),
        ('INNERGRID', (0, 1), (-1, -1), 0.5, LINE),
        ('VALIGN', (0, 0), (-1, -1), 'TOP'),
        ('LEFTPADDING', (0, 0), (-1, -1), 6),
        ('RIGHTPADDING', (0, 0), (-1, -1), 6),
        ('TOPPADDING', (0, 0), (-1, -1), padding),
        ('BOTTOMPADDING', (0, 0), (-1, -1), padding),
    ]))
    return table


def callout(text, width=CONTENT_W, background=LIGHT, border=LINE, title=None):
    content = []
    if title:
        content.append(Paragraph(title, style('callout_title',
                                              fontName='Roboto-Bold',
                                              fontSize=9.8, leading=13,
                                              textColor=DEEP, spaceAfter=2)))
    if isinstance(text, str):
        content.append(Paragraph(text, STYLES['legend']))
    else:
        content.extend(text)
    table = Table([[content]], colWidths=[width])
    table.setStyle(TableStyle([
        ('BACKGROUND', (0, 0), (-1, -1), background),
        ('BOX', (0, 0), (-1, -1), 0.8, border),
        ('ROUNDEDCORNERS', [5, 5, 5, 5]),
        ('LEFTPADDING', (0, 0), (-1, -1), 9),
        ('RIGHTPADDING', (0, 0), (-1, -1), 9),
        ('TOPPADDING', (0, 0), (-1, -1), 7),
        ('BOTTOMPADDING', (0, 0), (-1, -1), 7),
    ]))
    return table


def bullets(items, style_name='bullet'):
    return [Paragraph(item, STYLES[style_name], bulletText='•')
            for item in items]


class Heading(Paragraph):
    def __init__(self, text, level, toc_text=None, style_name=None):
        super().__init__(
            text, STYLES[style_name or ('h1' if level == 0 else 'h2')])
        self.level = level
        self.toc_text = toc_text or text


class GuideDoc(BaseDocTemplate):
    def __init__(self, filename, **kw):
        super().__init__(filename, **kw)
        self.bookmark = 0

    def beforeDocument(self):
        self.bookmark = 0

    def afterFlowable(self, flowable):
        if not isinstance(flowable, Heading):
            return
        self.bookmark += 1
        key = 'b%d' % self.bookmark
        self.canv.bookmarkPage(key)
        self.canv.addOutlineEntry(flowable.toc_text, key,
                                  level=flowable.level, closed=False)
        if flowable.level == 0:
            self.notify('TOCEntry', (0, flowable.toc_text, self.page, key))


def draw_cover(canvas, doc):
    canvas.saveState()
    canvas.setFillColor(BAND)
    canvas.rect(0, PAGE_H - COVER_BAND, PAGE_W, COVER_BAND, stroke=0, fill=1)
    band = canvas.beginPath()
    band.rect(0, PAGE_H - COVER_BAND, PAGE_W, COVER_BAND)
    canvas.clipPath(band, stroke=0, fill=0)
    canvas.setFillColor(PURPLE)
    canvas.setFillAlpha(0.55)
    canvas.circle(PAGE_W - 22 * mm, PAGE_H - 18 * mm, 52 * mm, stroke=0, fill=1)
    canvas.setFillAlpha(0.35)
    canvas.circle(PAGE_W - 70 * mm, PAGE_H - COVER_BAND + 4 * mm, 24 * mm,
                  stroke=0, fill=1)
    canvas.setFillAlpha(1)
    canvas.setFillColor(colors.white)
    canvas.setFont('Roboto-Bold', 10.5)
    canvas.drawString(MARGIN_X, PAGE_H - 27 * mm, doc.spec.label)
    canvas.setFont('Roboto-Bold', 31)
    for index, line in enumerate(doc.spec.lines):
        canvas.drawString(MARGIN_X, PAGE_H - (46 + 13 * index) * mm, line)
    canvas.setFont('Roboto', 13)
    canvas.drawString(MARGIN_X, PAGE_H - 72 * mm, doc.spec.subtitle)
    canvas.setFont('Roboto', 10)
    canvas.drawString(MARGIN_X, PAGE_H - COVER_BAND + 11 * mm, audience(doc))
    canvas.restoreState()


def audience(doc):
    return 'Yönetici (admin) ekranları için · %s %d' % (
        MONTHS[doc.dates.today.month - 1], doc.dates.today.year)


def draw_banner(canvas, doc):
    canvas.saveState()
    canvas.setFillColor(BAND)
    canvas.rect(0, PAGE_H - BANNER, PAGE_W, BANNER, stroke=0, fill=1)
    band = canvas.beginPath()
    band.rect(0, PAGE_H - BANNER, PAGE_W, BANNER)
    canvas.clipPath(band, stroke=0, fill=0)
    canvas.setFillColor(PURPLE)
    canvas.setFillAlpha(0.55)
    canvas.circle(PAGE_W - 20 * mm, PAGE_H - 4 * mm, 30 * mm, stroke=0, fill=1)
    canvas.setFillAlpha(1)
    canvas.setFillColor(colors.white)
    canvas.setFont('Roboto-Bold', 9)
    canvas.drawString(MARGIN_X, PAGE_H - 11 * mm, doc.spec.label)
    canvas.setFont('Roboto-Bold', 22)
    canvas.drawString(MARGIN_X, PAGE_H - 21.5 * mm, doc.spec.lines[0])
    canvas.setFont('Roboto', 10.5)
    canvas.drawString(MARGIN_X, PAGE_H - 28.5 * mm, doc.spec.subtitle)
    canvas.setFont('Roboto', 8.5)
    canvas.drawRightString(PAGE_W - MARGIN_X, PAGE_H - 11 * mm, audience(doc))
    canvas.restoreState()
    draw_footer(canvas, doc)


def draw_footer(canvas, doc):
    canvas.saveState()
    canvas.setStrokeColor(LINE)
    canvas.setLineWidth(0.7)
    canvas.line(MARGIN_X, 11 * mm, PAGE_W - MARGIN_X, 11 * mm)
    canvas.setFont('Roboto-Medium', 8.5)
    canvas.setFillColor(MUTED)
    canvas.drawRightString(PAGE_W - MARGIN_X, 7 * mm, str(doc.page))
    canvas.restoreState()


def draw_page(canvas, doc):
    canvas.saveState()
    canvas.setStrokeColor(LINE)
    canvas.setLineWidth(0.7)
    canvas.line(MARGIN_X, PAGE_H - 13 * mm, PAGE_W - MARGIN_X, PAGE_H - 13 * mm)
    canvas.setFont('Roboto', 8)
    canvas.setFillColor(MUTED)
    canvas.drawString(MARGIN_X, PAGE_H - 11 * mm, doc.spec.title)
    canvas.restoreState()
    draw_footer(canvas, doc)


class Guide:
    def __init__(self, shots_dir, dates):
        self.shots_dir = shots_dir
        self.dates = dates
        self.story = []
        self.pending = []
        self.section = 0
        self.step = 0

    def flush(self):
        if self.pending:
            self.story.append(KeepTogether(self.pending))
            self.pending = []

    def add(self, *flowables):
        self.flush()
        self.story.extend(flowables)

    def para(self, text, style_name='body'):
        paragraph = Paragraph(text, STYLES[style_name])
        if self.pending:
            self.pending.append(paragraph)
        else:
            self.story.append(paragraph)

    def part(self, label):
        self.add(PageBreak())
        self.pending = [Paragraph(label, STYLES['part'])]

    def heading(self, title, new_page=False):
        if new_page:
            self.add(PageBreak())
        self.section += 1
        self.step = 0
        text = '%d. %s' % (self.section, title)
        if self.pending:
            self.pending.append(Heading(text, 0))
        else:
            self.story.append(CondPageBreak(200))
            self.pending = [Heading(text, 0)]

    def shot(self, name, **kw):
        return Shot(self.shots_dir, name, **kw)

    def shot_step(self, name, title, marks=(), intro=None, after=None,
                  crop=None, pad=12, side=False, max_h=None, tip=None,
                  max_scale=MAX_SCALE, badges=None, tight=(), keys=None,
                  section=False, side_w=0.5):
        items = self.pending
        self.pending = []
        if section:
            self.section += 1
            self.step = 0
            items.append(Heading('%d. %s' % (self.section, title), 0,
                                 style_name='step'))
        else:
            self.step += 1
            items.append(
                Heading('%d.%d %s' % (self.section, self.step, title), 1))
        if intro:
            items.append(Paragraph(intro, STYLES['body']))
        if side:
            shot = Shot(self.shots_dir, name, crop=crop, pad=pad,
                        max_w=CONTENT_W * side_w, max_h=max_h or 500,
                        max_scale=max_scale, badges=badges, tight=tight,
                        keys=keys)
            right_w = CONTENT_W - shot.width - 16
            right = []
            if marks:
                right.append(legend(marks, right_w))
            if after:
                right.append(Spacer(1, 4))
                right.append(Paragraph(after, STYLES['legend']))
            if tip:
                right.append(Spacer(1, 6))
                right.append(callout(tip, width=right_w, background=NOTE_BG,
                                     border=NOTE_LINE))
            table = Table([[shot, right]], colWidths=[shot.width + 16, right_w])
            table.setStyle(TableStyle([
                ('VALIGN', (0, 0), (-1, -1), 'TOP'),
                ('LEFTPADDING', (0, 0), (-1, -1), 0),
                ('RIGHTPADDING', (0, 0), (-1, -1), 0),
                ('TOPPADDING', (0, 0), (-1, -1), 2),
                ('BOTTOMPADDING', (0, 0), (-1, -1), 0),
            ]))
            items.append(Spacer(1, 3))
            items.append(table)
        else:
            shot = Shot(self.shots_dir, name, crop=crop, pad=pad,
                        max_h=max_h or 400, max_scale=max_scale,
                        badges=badges, tight=tight, keys=keys)
            shot.hAlign = 'CENTER'
            items.append(Spacer(1, 3))
            items.append(shot)
            if marks:
                items.append(Spacer(1, 7))
                items.append(legend(marks, CONTENT_W))
            if after:
                items.append(Spacer(1, 3))
                items.append(Paragraph(after, STYLES['legend']))
            if tip:
                items.append(Spacer(1, 6))
                items.append(callout(tip, background=NOTE_BG, border=NOTE_LINE))
        self.check(name, shot.labels, marks)
        self.add(KeepTogether(items))

    @staticmethod
    def check(name, labels, marks):
        explained = {key for key, _ in marks}
        if labels != explained:
            raise ValueError('%s: görseldeki işaretler %s, açıklananlar %s' %
                             (name, sorted(labels), sorted(explained)))

    def pair_step(self, title, shots, marks, intro=None, after=None,
                  max_h=520):
        self.step += 1
        items = self.pending
        self.pending = []
        items.append(
            Heading('%d.%d %s' % (self.section, self.step, title), 1))
        if intro:
            items.append(Paragraph(intro, STYLES['body']))
        gap = 14
        column_w = (CONTENT_W - gap) / 2
        row = []
        labels = set()
        for spec in shots:
            shot = Shot(self.shots_dir, spec['name'], crop=spec.get('crop'),
                        max_w=column_w, max_h=max_h,
                        badges=spec.get('badges'), label_offset=len(labels))
            labels |= shot.labels
            row.append(shot)
        self.check(title, labels, marks)
        table = Table([row], colWidths=[column_w + gap / 2] * 2)
        table.setStyle(TableStyle([
            ('VALIGN', (0, 0), (-1, -1), 'TOP'),
            ('ALIGN', (0, 0), (-1, -1), 'CENTER'),
            ('LEFTPADDING', (0, 0), (-1, -1), 0),
            ('RIGHTPADDING', (0, 0), (-1, -1), 0),
            ('TOPPADDING', (0, 0), (-1, -1), 2),
            ('BOTTOMPADDING', (0, 0), (-1, -1), 0),
        ]))
        items += [Spacer(1, 3), table, Spacer(1, 7), legend(marks, CONTENT_W)]
        if after:
            items.append(Spacer(1, 3))
            items.append(Paragraph(after, STYLES['legend']))
        self.add(KeepTogether(items))

    def group(self, title):
        self.flush()
        self.pending = [Heading(title, 0, style_name='group')]

    def case(self, number, title, lines, example=None, shot=None,
             caption=None, side=False):
        inner_w = CONTENT_W - 20
        badge_w = 2 * BADGE_R + 8
        header = Table([[Badge(str(number), color=BAND),
                         Paragraph(title, STYLES['case_title'])]],
                       colWidths=[badge_w, inner_w - badge_w])
        header.setStyle(TableStyle([
            ('VALIGN', (0, 0), (-1, -1), 'MIDDLE'),
            ('LEFTPADDING', (0, 0), (-1, -1), 0),
            ('RIGHTPADDING', (0, 0), (-1, -1), 0),
            ('TOPPADDING', (0, 0), (-1, -1), 0),
            ('BOTTOMPADDING', (0, 0), (-1, -1), 0),
        ]))
        text = bullets(lines, 'case')
        if example:
            text.append(Paragraph('<b>Örnek:</b> ' + example,
                                  STYLES['example']))
        content = [header, Spacer(1, 4)]
        if shot:
            figure_w = inner_w * 0.42 if side else inner_w
            image = Shot(self.shots_dir, shot['name'], crop=shot.get('crop'),
                         pad=shot.get('pad', 8), max_w=figure_w,
                         max_h=shot.get('max_h', 260),
                         max_scale=shot.get('max_scale', MAX_SCALE),
                         show_marks=False)
            image.hAlign = 'CENTER'
            figure = [image]
            if caption:
                figure.append(Paragraph(caption, STYLES['caption']))
            if side:
                row = Table([[text, figure]],
                            colWidths=[inner_w - figure_w - 12, figure_w + 12])
                row.setStyle(TableStyle([
                    ('VALIGN', (0, 0), (-1, -1), 'TOP'),
                    ('ALIGN', (1, 0), (1, 0), 'CENTER'),
                    ('LEFTPADDING', (0, 0), (-1, -1), 0),
                    ('RIGHTPADDING', (0, 0), (-1, -1), 0),
                    ('LEFTPADDING', (1, 0), (1, 0), 12),
                    ('TOPPADDING', (0, 0), (-1, -1), 0),
                    ('BOTTOMPADDING', (0, 0), (-1, -1), 0),
                ]))
                content.append(row)
            else:
                content += text + [Spacer(1, 6)] + figure
        else:
            content += text
        card = Table([[content]], colWidths=[CONTENT_W])
        card.setStyle(TableStyle([
            ('ALIGN', (0, 0), (-1, -1), 'CENTER'),
            ('BACKGROUND', (0, 0), (-1, -1), LIGHT),
            ('BOX', (0, 0), (-1, -1), 0.8, LINE),
            ('ROUNDEDCORNERS', [6, 6, 6, 6]),
            ('LEFTPADDING', (0, 0), (-1, -1), 10),
            ('RIGHTPADDING', (0, 0), (-1, -1), 10),
            ('TOPPADDING', (0, 0), (-1, -1), 8),
            ('BOTTOMPADDING', (0, 0), (-1, -1), 9),
        ]))
        items = self.pending
        self.pending = []
        items += [card, Spacer(1, 8)]
        self.add(KeepTogether(items))


def q(text):
    return '“%s”' % text


def full_story(guide):
    d = guide.dates
    given = d.at(10)
    resume = d.at(11)
    moved = d.at(17)
    moved_resume = d.at(18)
    mehmet_given = d.at(-4)
    zil_given = d.at(-2)
    old_test = d.at(-100)
    wait = lambda text: '<font color="%s">%s</font>' % (WAIT, text)
    passed = lambda text: '<font color="%s">%s</font>' % (PASSED, text)
    S = STYLES

    def cover_card(title, texts, shot):
        cell = [Paragraph(title, S['card_title'])]
        for index, text in enumerate(texts):
            if index:
                cell.append(Spacer(1, 4))
            cell.append(Paragraph(text, S['card']))
        cell.append(Spacer(1, 10))
        cell.append(shot)
        return cell

    card_w = CONTENT_W / 2 - 6
    preview = dict(crop=[0, 0, 390, 760], show_marks=False,
                   max_w=card_w - 24, max_h=250)
    cards = Table([[
        cover_card('Kan Tahlili Notu', [
            'Doküman Kontrol listesinde her danışanın yanına not yazın: '
            'örneğin %s ya da %s. Not her zaman düzenlenebilir ve '
            'silinebilir.' % (
                q('Hatırlatma yapıldı, %s tarihinde kan tahlili yaptıracak' %
                  d.long(given)),
                q('Bazı parametreler eksik')),
            'İsterseniz <b>danışanın verdiği tarihi</b> de girin: o tarih '
            'dahil bu danışan için kan tahlili hatırlatması yapılmaz, danışan '
            'yine listede kalır.',
        ], guide.shot('dk_17_telefon', **preview)),
        '',
        cover_card('Sohbette Diyet', [
            'Danışanla sohbet ederken sağ üstteki <b>Diyet</b> düğmesine '
            'basın: danışanın güncel diyeti sohbetten çıkmadan açılır. Öğün '
            'fotoğrafını diyetle hemen karşılaştırabilirsiniz.',
            'Dosya indirilmez; diyet uygulamanın içinde gösterilir ve yeni '
            'diyet yüklenince kendiliğinden yenilenir.',
        ], guide.shot('sohbet_05_telefon_alt_pencere', **preview)),
    ]], colWidths=[card_w, 12, card_w])
    cards.setStyle(TableStyle([
        ('VALIGN', (0, 0), (-1, -1), 'TOP'),
        ('ALIGN', (0, 0), (-1, -1), 'CENTER'),
        ('BACKGROUND', (0, 0), (0, 0), LIGHT),
        ('BACKGROUND', (2, 0), (2, 0), LIGHT),
        ('BOX', (0, 0), (0, 0), 0.8, LINE),
        ('BOX', (2, 0), (2, 0), 0.8, LINE),
        ('LEFTPADDING', (0, 0), (-1, -1), 11),
        ('RIGHTPADDING', (0, 0), (-1, -1), 11),
        ('LEFTPADDING', (1, 0), (1, 0), 0),
        ('RIGHTPADDING', (1, 0), (1, 0), 0),
        ('TOPPADDING', (0, 0), (-1, -1), 10),
        ('BOTTOMPADDING', (0, 0), (-1, -1), 12),
    ]))
    guide.add(Spacer(1, 4), cards)
    guide.add(NextPageTemplate('page'), PageBreak())

    guide.add(Paragraph('Kısaca neler değişti?', S['h1']))
    guide.add(*bullets([
        'Doküman Kontrol\'deki her tabloya <b>NOT</b> sütunu eklendi. Her '
        'danışana not yazılabilir; not düzenlenebilir ya da silinebilir. Notu '
        'olmayan satırda sütun boş kalır, yalnızca soluk %s düğmesi '
        'görünür.' % q('Not ekle'),
        'Nota isteğe bağlı olarak <b>danışanın verdiği tarih</b> eklenebilir. '
        'O tarih dahil bu danışan için kan tahlili hatırlatması yapılmaz; '
        'danışan bulunduğu bölümde (ör. Gecikmiş) görünmeye devam eder.',
        'Tarih geçtiği hâlde tahlil yüklenmediyse hatırlatmalar ertesi gün '
        'yeniden başlar: tahlilinin 3 ayı dolmuş danışan için saat 10:30\'da '
        'Bildirimler › Sistem\'e %s bildirimi düşer; ilk kan tahlilini '
        'yüklemeyen danışan yeniden günlük %s listesine girer.' % (
            q('Kan tahlili için verilen tarih geçti'),
            q('Kan tahlili eksik danışanlar')),
        'Not, danışanın <b>Detay</b> sekmesindeki Kan tahlili kartında da '
        'görünür ve oradan da düzenlenebilir.',
        'Sohbet ekranının sağ üstüne <b>Diyet</b> düğmesi eklendi. Danışana '
        'en son yüklenen diyet sohbetten çıkmadan açılır: bilgisayarda '
        'sohbetin yanında, telefonda alttan açılan pencerede.',
        'Diyet her açılışta indirilmez: dosya indirilmeden uygulama içinde '
        'gösterilir, tekrar açınca bekletmeden gelir ve yeni diyet yüklenince '
        'kendiliğinden yenilenir.',
    ]))
    guide.add(Spacer(1, 10))
    guide.add(callout([
        Paragraph('Bu kılavuz nasıl okunur?', style(
            'how', fontName='Roboto-Bold', fontSize=10, leading=13,
            textColor=DEEP, spaceAfter=3)),
        Paragraph('Ekran görüntülerindeki <font color="#F4511E"><b>turuncu '
                  'çerçeveler ve numaralar</b></font>, görselin altındaki ya '
                  'da yanındaki aynı numaralı açıklamayla eşleşir.',
                  S['legend']),
        Spacer(1, 3),
        Paragraph('Görsellerdeki danışanlar ve tarihler örnektir; görüntüler '
                  '%s günü alınmıştır. Kendi ekranınızda tarihler ve danışan '
                  'adları farklı olacaktır.' % d.long(d.today), S['legend']),
    ]))
    guide.add(Spacer(1, 12))
    guide.add(Paragraph('İçindekiler', S['h1']))
    toc = TableOfContents()
    toc.levelStyles = [S['toc0']]
    toc.dotsMinLevel = 0
    guide.add(toc)

    guide.part('BÖLÜM A · KAN TAHLİLİ NOTU')
    guide.heading('Kan tahlili notu nasıl çalışır?')
    guide.para(
        'Kan tahlili notu, yöneticinin bir danışan için kendine düştüğü kısa '
        'bir nottur. Doküman Kontrol listesinde ve danışanın Detay '
        'sekmesinde görünür. <b>Notu yalnızca yönetici hesapları görür</b>; '
        'danışanın uygulamasında not yoktur.')
    rows = [
        ['Not yok',
         'Sütun boş; yalnızca soluk %s düğmesi' % q('Not ekle'),
         'Normal akışında'],
        ['Yalnızca not (tarih girilmedi)',
         'Sarı kutuda not metni',
         'Değişmez'],
        ['Not + danışanın verdiği tarih (henüz gelmedi)',
         'Not ve mor satır: %s' % wait('Verilen tarih: %s · o güne kadar '
                                       'hatırlatma yok' % d.numeric(given)),
         'O tarih dahil yapılmaz; tahlil yüklenmezse ertesi gün yeniden '
         'başlar'],
        ['Verilen tarih geçti',
         'Not ve turuncu satır: %s' % passed(
             'Verilen tarih geçti: %s · hatırlatmalar yeniden başladı' %
             d.numeric(mehmet_given)),
         'Normal akışına döndü'],
    ]
    table = grid_table(
        ['Durum', 'NOT sütununda görünen', 'Kan tahlili hatırlatmaları'],
        rows, [0.27, 0.43, 0.30])
    guide.add(Spacer(1, 4), table, Spacer(1, 10))
    guide.add(Paragraph('Bilmeniz gerekenler', style(
        'sub', fontName='Roboto-Bold', fontSize=11, leading=15,
        textColor=DEEP, spaceAfter=4)))
    guide.add(*bullets([
        'Not <b>her danışana</b> yazılabilir: Gecikmiş, Yaklaşan, Tarihi '
        'bilinmiyor ve Güncel bölümlerinin hepsinde NOT sütunu vardır.',
        'Not en fazla 500 karakter olabilir. Tarih isteğe bağlıdır; geçmiş '
        'bir gün seçilemez, en fazla bir yıl sonrası seçilebilir.',
        '<b>Tarih girmek danışanı listeden çıkarmaz.</b> Danışan bulunduğu '
        'bölümde kalır ve gün sayacı (ör. %s) işlemeye devam eder; yalnızca '
        'hatırlatma yapılmaz.' % q('13 gün geçti'),
        'Tarih boyunca yapılmayan hatırlatmalar: tahlilin 3 ayı dolarken '
        'gelen bildirimler (bir gün önce ve gününde) ve ilk kan tahlilini '
        'yüklemeyen danışanlar için her gün gelen %s listesi.' %
        q('Kan tahlili eksik danışanlar'),
        'Tarih geçtiği hâlde tahlil yüklenmediyse hatırlatmalar <b>ertesi '
        'gün</b> yeniden başlar: tahlilinin 3 ayı dolmuş danışan için saat '
        '10:30\'da Bildirimler › Sistem\'e %s bildirimi düşer; ilk kan '
        'tahlilini yüklemeyen danışan ise yeniden günlük listeye girer.' %
        q('Kan tahlili için verilen tarih geçti'),
        'Danışan bu arada tahlilini yüklerse durumu Güncel olur ve yeni '
        'tahlilin 3 ay hatırlatmaları normal kurulur. Not kendiliğinden '
        'silinmez; işiniz bitince silebilirsiniz.',
    ]))

    guide.heading('Not ekleme (adım adım)', new_page=True)
    guide.para(
        'Örnek: Ayşe Yılmaz\'ı aradınız; danışan %s tarihinde kan tahlili '
        'yaptıracağını söyledi. O güne kadar hatırlatma gelmesin, ama danışan '
        'listede kalsın istiyorsunuz.' % d.long(given))
    guide.shot_step(
        'dk_01_not_sutunu', 'NOT sütununu bulun',
        intro='Doküman Kontrol sayfasında %s düğmesine basın. Danışanlar '
              'Gecikmiş, Yaklaşan, Tarihi bilinmiyor ve Güncel bölümlerinde '
              'listelenir.' % q('Kan tahlillerini kontrol et'),
        marks=[
            ('1', 'Her tabloda danışan adının sağında <b>NOT</b> sütunu '
                  'vardır. Yazılan not burada görünür.'),
            ('2', 'Notu olmayan danışanın satırında yalnızca soluk %s '
                  'düğmesi bulunur; sütun başka bir şey göstermez. Ayşe '
                  'Yılmaz için not yazmak üzere buna dokunun.' %
                  q('Not ekle')),
        ])
    guide.shot_step(
        'dk_02_bos_pencere', 'Kan Tahlili Notu penceresi açılır',
        pad=6,
        max_scale=DIALOG_SCALE,
        intro='Pencerenin üstünde danışanın adı yazar.',
        marks=[
            ('1', '<b>Not</b> alanı: hatırlatmanın sonucunu ya da eksikleri '
                  'kısaca yazın (en fazla 500 karakter).'),
            ('2', '<b>Danışanın verdiği tarih (isteğe bağlı)</b>. Tarih '
                  'girmezseniz yalnızca not kaydedilir; altındaki gri kutu '
                  'de bunu söyler.'),
            ('3', '<b>Kaydet</b>, not yazılana ya da tarih seçilene kadar '
                  'pasif kalır.'),
        ])
    guide.shot_step(
        'dk_03_not_yazildi', 'Notu yazın',
        pad=6,
        max_scale=DIALOG_SCALE,
        marks=[
            ('1', 'Not yazıldı. Bu hâliyle kaydederseniz yalnızca not '
                  'kaydedilir, hatırlatmalar değişmez.'),
            ('2', 'Danışan bir tarih verdiyse o güne kadar hatırlatma '
                  'gelmemesi için tarih satırına ya da sağdaki takvim '
                  'simgesine dokunun.'),
        ])
    guide.shot_step(
        'dk_04_tarih_secici', 'Danışanın verdiği tarihi girin',
        pad=6,
        max_scale=0.5,
        marks=[
            ('1', 'Tarih seçici yazarak giriş için açılır: tarihi gün.ay.yıl '
                  'biçiminde yazın (örn. %s). Takvimden seçmek isterseniz '
                  'soldaki takvim simgesine dokunun. Geçmiş bir gün '
                  'seçilemez.' % d.numeric(given)),
            ('2', '<b>Tamam</b> ile onaylayın. <b>İptal</b> tarih eklemeden '
                  'pencereye döner.'),
        ])
    guide.shot_step(
        'dk_05_tarih_girildi', 'Tarihin etkisini kontrol edin',
        pad=6,
        max_scale=DIALOG_SCALE,
        marks=[
            ('1', 'Seçilen tarih: %s. Sağdaki <b>×</b> (Tarihi kaldır) '
                  'tarihi geri alır.' % d.long(given)),
            ('2', 'Mor kutu ne olacağını açıklar: %s dahil bu danışan için '
                  'kan tahlili hatırlatması yapılmaz; tahlil yüklenmezse '
                  'hatırlatmalar %s tarihinde yeniden başlar; danışan '
                  'listede görünmeye devam eder.' % (d.long(given),
                                                     d.long(resume))),
            ('3', '<b>Kaydet</b> ile notu ve tarihi kaydedin.'),
        ])
    guide.shot_step(
        'dk_06_kaydedildi', 'Kaydedildi bilgisi',
        intro='Kaydedince %s penceresi neyin değiştiğini özetler.' %
              q('Başarılı'),
        after='Tahlilin 3 ayı verilen tarihe kadar doluyorsa (ya da zaten '
              'dolmuşsa) son satırda 3 ay hatırlatmasının hangi gün ve saate '
              'ertelendiği yazar; burada %s saat 10:30. Tarih geçmeden tahlil '
              'yüklenirse bu hatırlatma hiç gelmez. <b>Tamam</b> ile '
              'kapatın.' % d.long(resume),
        pad=6, max_scale=DIALOG_SCALE)
    guide.shot_step(
        'dk_07_satirda_not', 'Not listede görünür',
        crop=[205, 488, 1075, 800],
        marks=[
            ('1', 'Not, Ayşe Yılmaz\'ın satırında sarı kutuda görünür. '
                  'Açmak ya da değiştirmek için kutuya dokunmanız yeterli.'),
            ('2', 'Mor satır: %s.' % wait('Verilen tarih: %s · o güne kadar '
                                          'hatırlatma yok' %
                                          d.numeric(given))),
            ('3', 'Danışan Gecikmiş bölümünde kalır ve gün sayacı işlemeye '
                  'devam eder; yalnızca hatırlatma ertelenir.'),
        ])

    guide.heading('Notu düzenleme ve tarihi değiştirme')
    guide.para(
        'Danışan tarihi değiştirdiyse ya da yeni bilgi geldiyse notu '
        'güncelleyin. Örnek: Ayşe Yılmaz tahlili %s tarihine erteledi.' %
        d.long(moved))
    guide.shot_step(
        'dk_08_duzenleme_penceresi', 'Notu açın',
        pad=6,
        max_scale=DIALOG_SCALE,
        badges={'1': 'right'},
        tight={'1'},
        intro='Satırdaki not kutusuna dokunun (%s). Pencere kayıtlı not ve '
              'tarihle açılır.' % q('Notu düzenle'),
        marks=[
            ('1', '<b>Son düzenleme</b>: notun en son ne zaman '
                  'değiştirildiği.'),
            ('2', 'Kayıtlı not; üzerine yazarak değiştirebilirsiniz.'),
            ('3', '<b>Notu Sil</b>: notu ve varsa tarihi tamamen kaldırır '
                  '(Bölüm 5).'),
        ])
    guide.shot_step(
        'dk_09_not_ve_tarih_degisti', 'Notu ve tarihi değiştirin',
        pad=6,
        max_scale=DIALOG_SCALE,
        marks=[
            ('1', 'Not güncellendi.'),
            ('2', 'Tarih satırına dokunup yeni tarihi seçin: %s. Mor kutu '
                  'yeni tarihe göre güncellenir (hatırlatmalar %s tarihinde '
                  'yeniden başlar).' % (d.long(moved), d.long(moved_resume))),
            ('3', '<b>×</b> (Tarihi kaldır) ile tarihi silebilirsiniz '
                  '(Bölüm 4).'),
        ],
        after='Ardından <b>Kaydet</b>\'e basın; %s penceresi değişikliği '
              'özetler ve ertelenen hatırlatma yeni tarihe göre yeniden '
              'kurulur.' % q('Başarılı'))
    guide.shot_step(
        'dk_10_satir_guncellendi', 'Güncellenen satır',
        crop=[205, 488, 1075, 800],
        marks=[
            ('1', 'Satırda yeni not ve yeni tarih görünür: %s.' %
                  wait('Verilen tarih: %s · o güne kadar hatırlatma yok' %
                       d.numeric(moved))),
        ])

    guide.heading('Tarihi kaldırma')
    guide.para(
        'Danışan artık bir tarih vermiyorsa ya da hatırlatmaların hemen '
        'yeniden başlamasını istiyorsanız yalnızca tarihi kaldırın; not '
        'kalır.')
    guide.shot_step(
        'dk_11_tarih_kaldirildi', 'Tarihi silin',
        pad=6,
        max_scale=DIALOG_SCALE,
        intro='Nota dokunup pencereyi açın ve tarih satırındaki <b>×</b> '
              'simgesine basın.',
        marks=[
            ('1', 'Tarih kaldırıldı; satırda %s yazar.' %
                  q('Tarih girilmedi')),
            ('2', 'Gri kutu: tarih girmezseniz yalnızca not kaydedilir, kan '
                  'tahlili hatırlatmaları değişmez. Ardından <b>Kaydet</b>\'e '
                  'basın.'),
        ])
    guide.shot_step(
        'dk_12_tarih_kaldirildi_bilgi', 'Hatırlatmalar normale döner',
        max_scale=DIALOG_SCALE,
        after='Bilgi penceresi tarihin kaldırıldığını ve kan tahlili '
              'hatırlatmalarının normal akışına döndüğünü söyler. Ertelenmiş '
              'hatırlatma iptal olur; hatırlatmalar tarih hiç girilmemiş gibi '
              'devam eder.',
        pad=6)
    guide.shot_step(
        'dk_13_tarihsiz_not', 'Yalnızca not kalır',
        crop=[205, 488, 1075, 800],
        marks=[
            ('1', 'Satırda yalnızca not metni görünür; tarih satırı yoktur.'),
        ])

    guide.heading('Notu silme')
    guide.shot_step(
        'dk_14_silme_onayi', 'Silmeyi onaylayın',
        pad=6,
        max_scale=DIALOG_SCALE,
        intro='Nota dokunup pencereyi açın ve <b>Notu Sil</b>\'e basın. Onay '
              'penceresi açılır.',
        marks=[
            ('1', '<b>Sil</b> ile onaylayın; <b>Vazgeç</b> hiçbir şeyi '
                  'değiştirmez. Notta tarih varsa onay metni tarihin de '
                  'silineceğini belirtir.'),
        ],
        after='Silinince %s bilgisi çıkar. Notta tarih varsa hatırlatmalar '
              'normal akışına döner.' % q('Not silindi.'))
    guide.shot_step(
        'dk_15_not_silindi', 'Not silindi',
        crop=[205, 488, 1075, 800],
        marks=[
            ('1', 'Satırda yeniden soluk %s düğmesi görünür.' %
                  q('Not ekle')),
        ])

    guide.heading('Listede not durumları')
    guide.shot_step(
        'dk_16_farkli_durumlar', 'Aynı listede farklı durumlar',
        crop=[205, 488, 1075, 1250], max_h=520,
        marks=[
            ('1', 'Tarihi henüz gelmemiş not: %s.' %
                  wait('Verilen tarih … · o güne kadar hatırlatma yok')),
            ('2', 'Tarihi geçmiş not: %s. Danışanı yeniden arayıp notu '
                  'güncelleyebilir, yeni bir tarih girebilirsiniz.' %
                  passed('Verilen tarih geçti … · hatırlatmalar yeniden '
                         'başladı')),
            ('3', 'Tarihsiz not (örn. eksik parametreler); hatırlatmalar '
                  'değişmez. Not, Güncel bölümündeki danışanlara da '
                  'yazılabilir.'),
            ('4', 'Notu olmayan danışan: sütun boş, yalnızca soluk %s.' %
                  q('Not ekle')),
        ])

    guide.heading('Telefonda Doküman Kontrol')
    guide.shot_step(
        'dk_17_telefon', 'Not, danışan adının altında',
        side=True, max_h=520,
        intro='Dar ekranlarda NOT sütunu yerine not, danışan bilgilerinin '
              'altında gösterilir.',
        marks=[
            ('1', 'Tarihi henüz gelmemiş not (mor satır).'),
            ('2', 'Tarihi geçmiş not (turuncu satır). Uzun notlar kısaltılır '
                  '(…); tamamını görmek ve düzenlemek için nota dokunun.'),
        ],
        after='Not ekleme, düzenleme, tarih ve silme adımları bilgisayardaki '
              'gibidir.')

    guide.heading('Danışan Detay\'da kan tahlili notu')
    guide.para(
        'Not, danışan sayfasının <b>Detay</b> sekmesindeki Kan tahlili '
        'kartında da görünür. Buradan yapılan değişiklik Doküman Kontrol '
        'listesine de yansır.')
    guide.shot_step(
        'detay_01_kart_not', 'Notu olan danışan',
        pad=8,
        marks=[
            ('1', 'Kan tahlili notu: not metni ve varsa danışanın verdiği '
                  'tarih.'),
            ('2', '<b>Düzenle</b>: aynı Kan Tahlili Notu penceresini açar.'),
        ])
    guide.shot_step(
        'detay_02_kart_notsuz', 'Notu olmayan danışan',
        pad=8,
        marks=[
            ('1', 'Notu olmayan danışanda <b>Not ekle</b> düğmesi bulunur.'),
        ])

    guide.heading('Tarih beklenirken tahlil yükleme')
    guide.para(
        'Danışanın verdiği tarih beklenirken <b>Dokümanlar</b> sekmesinden '
        'kan tahlili yüklerseniz ya da bir dokümanı Kan Tahlili sekmesine '
        'taşırsanız, pencere hatırlatmaların ne olacağını önceden gösterir. '
        'Örnekte %s tarihli eski bir tahlil taşınıyor; 3 ayı çoktan '
        'dolmuş.' % d.long(old_test))
    guide.shot_step(
        'dok_01_hatirlatma_onizleme', 'Hatırlatmalar kutusu',
        pad=8, max_h=430,
        marks=[
            ('1', 'Danışanın verdiği tarih (%s) dahil hatırlatma yapılmaz; '
                  'tahlil o güne kadar yenilenmezse hatırlatma %s, 10:30 '
                  'itibarıyla Sistem bildirimlerine düşer.' % (
                      d.long(given), d.long(resume))),
        ])
    guide.shot_step(
        'dok_02_ertelendi_bilgi', 'Taşıma sonrası bilgi',
        pad=8,
        marks=[
            ('1', 'Dosya kan tahlili olarak taşındı; 3 ay hatırlatması '
                  'verilen tarihten sonraki güne (%s saat 10:30) '
                  'ertelendi.' % d.long(resume)),
        ])

    guide.heading('Bildirimler: verilen tarih geçince')
    guide.shot_step(
        'zil_01_ertelenen_hatirlatma', 'Sistem bildirimi',
        side=True, crop=[0, 0, 420, 490], max_h=470,
        intro='Tahlilinin 3 ayı dolmuş danışanın verdiği tarih geçtiği hâlde '
              'tahlil yüklenmemişse, tarihten sonraki gün saat 10:30\'da zil '
              'simgesindeki Bildirimler ekranının <b>Sistem</b> sekmesine '
              'bildirim düşer.',
        marks=[
            ('1', '%s: danışan adı, son tahlil tarihi ve verilen tarih '
                  '(örnekte %s) yazar. <b>Danışanı aç</b> ile danışanın '
                  'sayfasına gidebilirsiniz.' % (
                      q('Kan tahlili için verilen tarih geçti'),
                      d.numeric(zil_given))),
        ],
        after='Tarih girilmemiş danışanlar için normal %s bildirimi aynen '
              'devam eder (alttaki örnek). İlk kan tahlilini hiç yüklemeyen '
              'danışan bu bildirimi almaz; verilen tarihin ertesi gününden '
              'itibaren yeniden günlük %s listesinde görünür.' % (
                  q('Kan tahlilinin üzerinden 3 ay geçti'),
                  q('Kan tahlili eksik danışanlar')))

    guide.heading('Kan Tahlili Test sayfasında kontrol')
    guide.para(
        '<b>Kan Tahlili Test</b> sayfasındaki tarama önizlemesi, seçilen gün '
        'için günlük listeye girecek danışanları gösterir. Tarih bekleyen '
        'danışanlar ayrı bir başlık altında, listeye dönecekleri günle '
        'birlikte yazılır.')
    guide.shot_step(
        'tarama_01_bekleyenler', 'Tarama önizlemesi',
        badges={'2': 'right'},
        pad=6, max_h=330,
        marks=[
            ('1', '<b>Danışanın verdiği tarihi bekleyenler</b>: o gün '
                  'listeye girmeyen danışanlar.'),
            ('2', 'Danışan ve listeye döneceği gün (verilen tarihin ertesi '
                  'günü).'),
        ],
        after='Sayfadaki kontrol listesine de yeni adımlar eklendi: Doküman '
              'Kontrol\'de not, danışanın verdiği tarih ve Sohbette Diyet.')

    guide.part('BÖLÜM B · SOHBETTE DİYET')
    guide.heading('Sohbette Diyet nasıl çalışır?')
    guide.add(*bullets([
        'Bir danışanla sohbeti açtığınızda sağ üstte <b>Diyet</b> düğmesi '
        'görünür. Danışanlar bu düğmeyi görmez.',
        'Düğme danışana <b>en son yüklenen diyeti</b> açar. Panelin başındaki '
        'diyet adı ve yüklenme tarihi hangi diyete baktığınızı gösterir.',
        'Diyet uygulamanın içinde gösterilir; <b>PDF ya da dosya '
        'indirilmez</b>. Bir kez açıldıktan sonra yeniden açınca bekletmeden '
        'gelir.',
        'Bu sırada danışana yeni bir diyet yüklenirse açık panel '
        'kendiliğinden yeni diyete geçer.',
        'Geniş ekranda (bilgisayar, yatay tablet) diyet sohbetin sağında '
        'açılır; sohbeti okumaya ve yazmaya devam edebilirsiniz.',
        'Telefonda ve dar pencerede diyet alttan açılan bir pencerede '
        'gösterilir; kapatınca sohbete dönersiniz.',
        'Öğünler kapalı gelir; içeriğini görmek için öğüne dokunun.',
    ]))
    guide.heading('Geniş ekranda (bilgisayar, tablet)')
    guide.para(
        'Örnek: Ayşe Yılmaz öğle yemeğinin fotoğrafını gönderdi ve uygun olup '
        'olmadığını soruyor.')
    guide.shot_step(
        'sohbet_01_diyet_dugmesi', 'Diyet düğmesi',
        marks=[
            ('1', '<b>Diyet</b> düğmesi sohbetin sağ üstündedir. Basınca '
                  'diyet sohbetin yanında açılır.'),
        ])
    guide.shot_step(
        'sohbet_02_panel_acik', 'Diyet paneli',
        badges={'1': 'right'},
        marks=[
            ('1', 'Diyetin adı ve yüklenme tarihi: doğru diyete baktığınızı '
                  'buradan anlarsınız. Üstteki kutuda su ve spor hedefleri '
                  'yer alır.'),
            ('2', 'Öğünler saatleriyle listelenir; içeriğini görmek için '
                  'öğüne dokunun.'),
            ('3', '<b>×</b> (Diyeti kapat) paneli kapatır. Diyet düğmesine '
                  'yeniden basmak da paneli açıp kapatır.'),
        ])
    guide.shot_step(
        'sohbet_03_ogun_karsilastirma', 'Fotoğrafı diyetle karşılaştırın',
        badges={'2': 'right'},
        marks=[
            ('1', 'Danışanın gönderdiği öğün fotoğrafı.'),
            ('2', 'Diyetteki öğle öğünü açıldı: %s yazıyor; danışan 2 dilim '
                  'yediğini söylüyor.' % q('1 dilim tam buğday ekmeği')),
            ('3', 'Panel açıkken cevabınızı yazıp gönderebilirsiniz.'),
        ])
    guide.heading('Telefonda')
    guide.pair_step(
        'Diyet düğmesi ve alt pencere',
        shots=[{'name': 'sohbet_04_telefon_dugme'},
               {'name': 'sohbet_05_telefon_alt_pencere'}],
        marks=[
            ('1', 'Telefonda da <b>Diyet</b> düğmesi sağ üsttedir. Yazmakta '
                  'olduğunuz mesaj diyet açılıp kapanınca kaybolmaz.'),
            ('2', 'Diyet, ekranın büyük kısmını kaplayan alt pencerede '
                  'açılır. Öğüne dokunarak içeriğini görün (burada Öğle '
                  'açık).'),
            ('3', '<b>×</b> ile ya da pencerenin dışına dokunarak kapatın; '
                  'sohbet olduğu gibi kalır.'),
        ])
    guide.heading('Diyeti olmayan danışan')
    guide.shot_step(
        'sohbet_06_diyet_yok', 'Henüz diyet yüklenmemiş',
        crop=[836, 0, 1280, 800], side=True, max_h=440,
        marks=[
            ('1', 'Danışana henüz diyet yüklenmediyse panelde %s yazar. '
                  'Diyet yüklendiğinde panel kendiliğinden dolar.' %
                  q('Bu danışana henüz diyet yüklenmemiş.')),
        ])

    guide.heading('Sık sorulan sorular', new_page=True)
    faq = [
        ('Not danışana görünür mü?',
         'Hayır. Notlar yalnızca yönetici hesaplarında görünür; danışanın '
         'uygulamasında not yoktur.'),
        ('Tarih girince danışan listeden çıkar mı?',
         'Hayır. Danışan bulunduğu bölümde kalır; yalnızca o tarih (dahil) '
         'geçene kadar kan tahlili hatırlatması gelmez.'),
        ('Verilen tarih geçince ne olur?',
         'Tahlil hâlâ yüklenmediyse ertesi gün satırdaki tarih turuncuya '
         'döner (%s) ve hatırlatmalar yeniden başlar: tahlilinin 3 ayı dolmuş '
         'danışan için saat 10:30\'da Bildirimler › Sistem\'e %s bildirimi '
         'düşer; ilk tahlilini yüklemeyen danışan yeniden günlük %s '
         'listesine girer.' % (
             q('hatırlatmalar yeniden başladı'),
             q('Kan tahlili için verilen tarih geçti'),
             q('Kan tahlili eksik danışanlar'))),
        ('Danışan tahlilini yüklerse not ne olur?',
         'Not olduğu gibi kalır; danışanın durumu Güncel olur ve yeni '
         'tahlilin 3 ay hatırlatmaları normal kurulur. İsterseniz notu '
         'silebilirsiniz.'),
        ('Tarihi yanlış girdim, ne yapmalıyım?',
         'Nota dokunun, tarihi değiştirin ya da × ile kaldırın ve kaydedin. '
         'Hatırlatmalar yeni duruma göre hemen düzenlenir.'),
        ('Yalnızca not yazıp tarih girmezsem ne olur?',
         'Not kaydedilir, hatırlatmalar hiç değişmez.'),
        ('Diyet düğmesi diyeti her seferinde indiriyor mu?',
         'Hayır. Diyet dosya olarak indirilmez, uygulamanın içinde '
         'gösterilir. Bir kez açıldıktan sonra yeniden açınca bekletmeden '
         'gelir; yeni diyet yüklenince kendiliğinden güncellenir.'),
        ('Diyet panelinde hangi diyet görünür?',
         'Danışana en son yüklenen diyet. Panelin başındaki ad ve yüklenme '
         'tarihi hangi diyet olduğunu gösterir.'),
        ('Panel açıkken mesaj yazabilir miyim?',
         'Evet. Geniş ekranda sohbet panelin yanında kullanılmaya devam '
         'eder; telefonda alt pencereyi kapatınca yazdığınız mesaj yerinde '
         'durur.'),
    ]
    for question, answer in faq:
        guide.add(KeepTogether([Paragraph(question, S['faq_q']),
                                Paragraph(answer, S['body'])]))


def basic_story(guide):
    d = guide.dates
    wait = lambda text: '<font color="%s">%s</font>' % (WAIT, text)
    guide.para(
        'Doküman Kontrol listesindeki her danışana kısa bir not '
        'yazabilirsiniz; örneğin %s ya da %s. Danışan bir tarih verdiyse '
        'onu da girin: <b>o tarih dahil bu danışana kan tahlili hatırlatması '
        'yapılmaz</b>, danışan yine listede kalır. Notları yalnızca yönetici '
        'hesapları görür.' % (
            q('Hatırlatma yapıldı, %s kan tahlili yaptıracak' %
              d.on(d.at(10))),
            q('Bazı parametreler eksik')))
    guide.shot_step(
        'dk_01_not_sutunu', '%s düğmesine basın' % q('Not ekle'),
        section=True, crop=[205, 452, 1075, 765], max_h=150,
        intro='Doküman Kontrol sayfasında %s düğmesine basın; danışanlar '
              'listelenir.' % q('Kan tahlillerini kontrol et'),
        marks=[
            ('1', '<b>NOT</b> sütunu: yazılan notlar burada görünür.'),
            ('2', 'Notu olmayan danışanda yalnızca soluk %s düğmesi vardır. '
                  'Basınca not penceresi açılır.' % q('Not ekle')),
        ])
    guide.shot_step(
        'detay_01_kart_not', 'Danışan sayfasından da yapılabilir',
        section=True, side=True, side_w=0.42, pad=8,
        marks=[
            ('1', 'Danışanın <b>Detay</b> sekmesindeki Kan tahlili kartında '
                  'not ve varsa danışanın verdiği tarih görünür.'),
            ('2', 'Notu olmayan danışanda <b>Not ekle</b>, notu olanda '
                  '<b>Düzenle</b> yazar; ikisi de aynı not penceresini '
                  'açar.'),
        ])
    guide.shot_step(
        'dk_05b_not_ve_tarih', 'Notu yazın, isterseniz tarihi girin',
        section=True, side=True, side_w=0.46, pad=6, max_h=330,
        marks=[
            ('1', 'Notu yazın (en fazla 500 karakter).'),
            ('2', '<b>Danışanın verdiği tarih</b> isteğe bağlıdır. Dokunun, '
                  'tarihi yazın ya da takvimden seçin ve <b>Tamam</b>\'a '
                  'basın. Altındaki mor kutu ne olacağını anlatır.'),
            ('3', '<b>Kaydet</b>\'e basın. Çıkan bilgi penceresini '
                  '<b>Tamam</b> ile kapatın.'),
        ])
    guide.shot_step(
        'dk_07_satirda_not', 'Not listede görünür', section=True,
        crop=[205, 676, 1075, 792],
        marks=[
            ('1', 'Not, danışanın satırında sarı kutuda görünür.'),
            ('2', 'Tarih girildiyse mor yazı çıkar: %s.' %
                  wait('o güne kadar hatırlatma yok')),
            ('3', 'Danışan Doküman Kontrol listesinde kalır, gün sayacı '
                  'işlemeye devam eder.'),
        ])
    guide.shot_step(
        'dk_08_duzenleme_penceresi', 'Notu düzenleyin ya da silin',
        section=True, side=True, side_w=0.46, pad=6, max_h=330,
        keys=('2', '3'),
        intro='Sarı nota dokunun; pencere kayıtlı notla açılır.',
        marks=[
            ('1', 'Notu ya da tarihi değiştirip <b>Kaydet</b>\'e basın. '
                  'Tarihi kaldırmak için tarihin yanındaki <b>×</b> '
                  'simgesine dokunun.'),
            ('2', '<b>Notu Sil</b>: onay penceresinde <b>Sil</b>\'e basın; '
                  'not ve tarih birlikte silinir.'),
        ])
    guide.add(Spacer(1, 4), callout(bullets([
        'Tarih girerseniz o tarih dahil kan tahlili hatırlatması gelmez. '
        'Tarih geçtiği hâlde tahlil yüklenmediyse hatırlatmalar ertesi gün '
        'yeniden başlar.',
        'Tarih girmezseniz hatırlatmalar değişmez; not yalnızca bilgi '
        'içindir.',
        'Telefonda not, danışan adının altında görünür; kullanım aynıdır.',
        'Hangi durumda ne olacağı %s kılavuzunda anlatılır.' %
        q('Kan Tahlili Notu · Hangi durumda ne olur?'),
    ]), background=NOTE_BG, border=NOTE_LINE, title='Bilmeniz gerekenler'))


def cases_story(guide):
    d = guide.dates
    given = d.at(10)
    resume = d.at(11)
    wait = lambda text: '<font color="%s">%s</font>' % (WAIT, text)
    passed = lambda text: '<font color="%s">%s</font>' % (PASSED, text)
    alert = q('Kan tahlili için verilen tarih geçti')
    missing = q('Kan tahlili eksik danışanlar')
    overdue = d.at(-13)
    within = d.at(6)
    later = d.at(45)
    guide.para(
        'Kan tahlili notuna <b>danışanın verdiği tarihi</b> girdiğinizde ne '
        'olacağı danışanın tahlil durumuna göre değişir. Aşağıda önce örnekli '
        'bir özet tablo, sonra her durum ayrı ayrı anlatılıyor.')
    guide.add(callout(bullets([
        'Örneklerde bugün <b>%s</b>; danışan tahlil için <b>%s</b> '
        'tarihini verdi ve bu tarih nota girildi.' % (d.long(d.today),
                                                      d.long(given)),
        '<b>Liste</b>: Doküman Kontrol sayfasındaki danışan listesi '
        '(Gecikmiş, Yaklaşan, Güncel… bölümleri). %s: danışan bu listede '
        'görünmeye devam eder, gün sayacı (ör. %s) işler.' % (
            q('Listede kalır'), q('13 gün geçti')),
        '<b>Bildirim</b>: Bildirimler › Sistem\'e saat 10:30\'da gelen kan '
        'tahlili hatırlatması; normalde son tahlilin 3 ayı dolmadan 1 gün '
        'önce ve 3 ayın dolduğu gün gelir.',
        '<b>Günlük liste</b>: ilk kan tahlilini yüklemeyen danışanları '
        'gösteren ve her gün Bildirimler › Sistem\'e gelen %s bildirimi; '
        'Doküman Kontrol listesinden ayrıdır.' % missing,
    ]), background=NOTE_BG, border=NOTE_LINE,
        title='Tabloyu okumadan önce'))
    guide.add(Heading('Özet tablo', 0, style_name='group'), grid_table(
        ['Durum', 'Ne olur?', 'Örnek'], [
            ['1. Yalnızca not yazıldı (tarih yok)',
             'Hiçbir şey değişmez; not yalnızca bilgi içindir.',
             'Tarih girmeden %s yazıldı: bildirimler eskisi gibi gelir.' %
             q('Bazı parametreler eksik')],
            ['2. Danışanın verdiği tarih girildi',
             'Tarihin ertesi gününe kadar bildirim gelmez; ertesi gün '
             '10:30\'dan itibaren yeniden gelir. Danışan listede kalır.',
             '%s dahil bildirim gelmez; tahlil yüklenmediyse %s 10:30\'dan '
             'itibaren yeniden gelir.' % (d.short(given), d.short(resume))],
            ['3. Tahlilin 3 ayı zaten dolmuş (Gecikmiş)',
             'Tarih geçer ve tahlil yüklenmezse ertesi gün 10:30\'da %s '
             'bildirimi gelir.' % alert,
             '3 ayı %s doldu. Tahlil yüklenmezse bildirim %s 10:30\'da '
             'gelir.' % (d.on(overdue), d.short(resume))],
            ['4. Tahlilin 3 ayı verilen tarihe kadar doluyor',
             '3 ay dolmadan 1 gün önceki ve 3 ayın dolduğu günkü bildirimler '
             'gelmez; yerine tarihin ertesi günü 10:30\'da tek bildirim '
             'gelir.',
             '3 ayı %s doluyor. %s ve %s bildirim gelmez; tahlil yüklenmezse '
             'tek bildirim %s 10:30\'da gelir.' % (
                 d.on(within), d.short(d.at(5)), d.on(within),
                 d.short(resume))],
            ['5. Tahlilin 3 ayı verilen tarihten sonra doluyor',
             'Değişiklik olmaz; bildirimler normal günlerinde gelir.',
             '3 ayı %s doluyor. Bildirimler her zamanki gibi %s ve %s '
             'gelir.' % (d.on(later), d.short(d.at(44)), d.on(later))],
            ['6. Danışanın hiç kan tahlili yok',
             'Tarih geçene kadar günlük listeye girmez; Doküman Kontrol '
             'listesinde görünmeye devam eder.',
             '%s dahil günlük listede görünmez. Tahlil yüklenmezse %s '
             'günlük listeye geri döner.' % (d.short(given), d.on(resume))],
            ['7. Tarih beklenirken kan tahlili eklendi',
             'Yeni tahlil: bekleyen bildirim iptal olur. 3 ayı dolmuş eski '
             'tahlil: bildirim tarihin ertesi gününe ertelenir.',
             '%s yeni tahlil eklendi: %s gelecek bildirim iptal olur. %s '
             'tarihli eski bir tahlil eklenseydi bildirim yine %s 10:30\'da '
             'gelirdi.' % (d.on(d.at(8)), d.on(resume), d.short(d.at(-104)),
                           d.short(resume))],
            ['8. Verilen tarih geçti, tahlil hâlâ yok',
             'Satırdaki yazı turuncu olur; bildirimler ertesi gün yeniden '
             'başlar.',
             '%s satırda turuncu %s yazısı çıkar; Durum 3 ve 4\'teki '
             'bildirim o gün 10:30\'da gelir.' % (d.on(resume), q(passed(
                 'Verilen tarih geçti: %s' % d.numeric(given))))],
            ['9. Tarih değiştirildi',
             'Bildirimler yeni tarihe göre yeniden kurulur.',
             '%s yerine %s girildi: bildirim %s yerine %s 10:30\'da '
             'gelir.' % (d.short(given), d.short(d.at(17)), d.short(resume),
                         d.short(d.at(18)))],
            ['10. Tarih kaldırıldı ya da not silindi',
             'Bildirimler, tarih hiç girilmemiş gibi normale döner.',
             'Tarih bugün kaldırıldı: 3 ayı %s dolan danışana %s ve %s yine '
             'bildirim gelir.' % (d.on(within), d.short(d.at(5)),
                                  d.on(within))],
        ], [0.24, 0.36, 0.40], padding=3))

    guide.group('Not ve tarih')
    guide.case(1, 'Yalnızca not yazıldı (tarih yok)', [
        'Not kaydedilir; kan tahlili hatırlatmaları hiç değişmez.',
        'Danışan Doküman Kontrol listesinde bulunduğu yerde kalır. Not '
        'yalnızca bilgi içindir.',
    ], example=q('Bazı parametreler eksik (B12, D vitamini, ferritin).'),
        shot={'name': 'dk_16_farkli_durumlar',
              'crop': [205, 1136, 1075, 1220]})
    guide.case(2, 'Danışanın verdiği tarih girildi', [
        'O tarih <b>dahil</b> bu danışan için kan tahlili bildirimi gelmez; '
        'bildirimler tarihin <b>ertesi günü</b> 10:30\'dan itibaren yeniden '
        'gelir.',
        'Danışan Doküman Kontrol listesinden çıkmaz: bulunduğu bölümde (ör. '
        'Gecikmiş) kalır, gün sayacı işlemeye devam eder.',
        'Satırda mor yazı çıkar: %s.' % wait(
            'Verilen tarih: %s · o güne kadar hatırlatma yok' %
            d.numeric(given)),
        'Tarih geçince ne olacağı danışanın tahlil durumuna göre değişir '
        '(Durum 3–6).',
    ], shot={'name': 'dk_07_satirda_not', 'crop': [205, 676, 1075, 792]})

    guide.group('Tarih beklenirken: danışanın tahlil durumuna göre')
    guide.case(3, 'Tahlilin 3 ayı zaten dolmuş (Gecikmiş danışan)', [
        'Tarih boyunca hatırlatma gelmez.',
        'Tarih geçtiği hâlde tahlil yüklenmediyse <b>ertesi gün saat '
        '10:30\'da</b> Bildirimler › Sistem\'e %s bildirimi düşer.' % alert,
        '3 ay bildirimi daha önce gelmiş olsa da tarih geçince bir kez daha '
        'hatırlatılır; danışan unutulmaz.',
    ], example='Tahlilin 3 ayı %s tarihinde doldu. Tahlil yüklenmezse '
               'bildirim %s, saat 10:30\'da gelir. Yandaki bildirimde '
               'danışan %s tarihini vermişti; bildirim %s, saat 10:30\'da '
               'geldi.' % (d.long(overdue), d.long(resume),
                           d.long(d.at(-2)), d.long(d.at(-1))),
        shot={'name': 'zil_01_ertelenen_hatirlatma',
              'crop': [0, 168, 420, 308], 'max_h': 200},
        caption='Örnekteki bildirim (Bildirimler › Sistem)', side=True)
    guide.case(4, 'Tahlilin 3 ayı verilen tarihe kadar doluyor', [
        '3 ay dolmadan 1 gün önceki ve 3 ayın dolduğu günkü hatırlatmalar '
        '<b>gelmez</b>.',
        'Bunların yerine, tahlil yüklenmediyse verilen tarihin ertesi günü '
        '10:30\'da tek bir %s bildirimi gelir.' % alert,
        'Notu kaydedince çıkan bilgi penceresi hatırlatmanın ertelendiği '
        'gün ve saati yazar.',
    ], example='Tahlilin 3 ayı %s tarihinde doluyor, danışan %s tarihini '
               'verdi. %s ve %s günlerinde hatırlatma gelmez; tahlil '
               'yüklenmezse bildirim %s, saat 10:30\'da gelir.' % (
                   d.long(within), d.long(given), d.short(d.at(5)),
                   d.short(within), d.long(resume)),
        shot={'name': 'dk_06_kaydedildi', 'max_scale': 0.42, 'pad': 0},
        caption='Kaydedince çıkan bilgi penceresi')
    guide.case(5, 'Tahlilin 3 ayı verilen tarihten sonra doluyor', [
        'Değişiklik yok: hatırlatmalar normal günlerinde, 3 ay dolmadan 1 '
        'gün önce ve dolduğu gün saat 10:30\'da gelir.',
        'Tek istisna: 3 ay, verilen tarihin tam ertesi günü doluyorsa 1 gün '
        'önceki hatırlatma verilen güne denk geldiği için gelmez; 3 ay '
        'hatırlatması normal gelir.',
    ], example='Tahlilin 3 ayı %s tarihinde doluyor, danışan %s tarihini '
               'verdi. Hatırlatmalar %s ve %s günlerinde normal gelir.' % (
                   d.long(later), d.long(given), d.short(d.at(44)),
                   d.short(later)))
    guide.case(6, 'Danışanın hiç kan tahlili yok (ilk tahlil eksik)', [
        'Verilen tarih dahil günlük listeye (her gün gelen %s bildirimi) '
        'girmez; Doküman Kontrol listesinde ise görünmeye devam eder.' %
        missing,
        'Tarih geçtiği hâlde tahlil yüklenmediyse ertesi günden itibaren '
        'günlük listede yeniden yer alır.',
        '<b>Kan Tahlili Test</b> sayfasındaki tarama önizlemesinde bu '
        'danışanlar %s başlığı altında, günlük listeye dönecekleri günle '
        'görünür.' % q('Danışanın verdiği tarihi bekleyenler'),
    ], shot={'name': 'tarama_01_bekleyenler', 'crop': [16, 276, 704, 448],
             'max_scale': 0.6},
        caption='Kan Tahlili Test sayfasında tarama önizlemesi')

    guide.group('Tarih beklenirken ve sonrasında')
    guide.case(7, 'Tarih beklenirken kan tahlili eklendi', [
        '<b>Yeni bir tahlil</b> eklenirse (yüklenir ya da Dokümanlar\'dan '
        'Kan Tahlili\'ne taşınırsa) ertelenen hatırlatma iptal olur. Danışan '
        'Güncel bölümüne geçer; yeni tahlilin 3 ay hatırlatmaları her '
        'zamanki gibi kurulur.',
        '<b>3 ayı dolmuş eski bir tahlil</b> eklenirse hatırlatma hemen '
        'gelmez, verilen tarihin ertesi günü 10:30\'a ertelenir. Yükleme ve '
        'taşıma penceresindeki <b>Hatırlatmalar</b> kutusu bunu kaydetmeden '
        'önce gösterir.',
        'Not kendiliğinden silinmez; işiniz bitince silebilirsiniz.',
    ], shot={'name': 'dok_01_hatirlatma_onizleme',
             'crop': [276, 540, 824, 652], 'max_scale': 0.6},
        caption='Eski bir tahlil taşınırken Hatırlatmalar kutusu')
    guide.case(8, 'Verilen tarih geçti, tahlil hâlâ yok', [
        'Tarihin ertesi günü satırdaki yazı turuncu olur: %s.' % passed(
            'Verilen tarih geçti: %s · hatırlatmalar yeniden başladı' %
            d.numeric(d.at(-4))),
        'Hatırlatmalar yeniden başlar: 3 ayı dolmuş tahlil için Sistem '
        'bildirimi (Durum 3 ve 4), ilk tahlili olmayan danışan için günlük '
        'liste (Durum 6).',
        'Not kendiliğinden silinmez. Danışanı yeniden arayıp notu '
        'güncelleyebilir, yeni bir tarih girebilirsiniz.',
    ], shot={'name': 'dk_16_farkli_durumlar',
             'crop': [205, 506, 1075, 626]})

    guide.group('Notu değiştirince')
    guide.case(9, 'Tarih değiştirildi', [
        'Hatırlatmalar yeni tarihe göre hemen yeniden kurulur; ertelenen '
        'bildirim yeni tarihin ertesi gününe (10:30) kayar.',
    ], example='Tarih %s yerine %s yapılırsa bildirim %s yerine %s, saat '
               '10:30\'da gelir.' % (d.long(given), d.long(d.at(17)),
                                     d.long(resume), d.long(d.at(18))))
    guide.case(10, 'Tarih kaldırıldı ya da not silindi', [
        'Ertelenen hatırlatma iptal olur; hatırlatmalar tarih hiç '
        'girilmemiş gibi normal akışına döner.',
        '3 ayı dolmuş ve bildirimi henüz gelmemiş bir tahlil varsa bildirim '
        'hemen Sistem\'e düşer; daha önce geldiyse yeniden gelmez.',
        'İlk tahlili olmayan danışan bir sonraki günlük listede yeniden yer '
        'alır.',
        'Not silinince satırda yeniden soluk %s düğmesi görünür.' %
        q('Not ekle'),
    ], shot={'name': 'dk_12_tarih_kaldirildi_bilgi', 'max_scale': 0.42,
             'pad': 0},
        caption='Tarih kaldırılınca çıkan bilgi penceresi')
    guide.add(Spacer(1, 2), callout(bullets([
        'Notları yalnızca yönetici hesapları görür; danışanın uygulamasında '
        'not yoktur.',
        'Paketi Aktif/Haftalık olmayan danışana kan tahlili hatırlatması '
        'zaten kurulmaz; not bunu değiştirmez.',
        'Not ve tarihin nasıl girildiği %s kılavuzunda anlatılır.' %
        q('Kan Tahlili Notu · Kısa Kullanım Kılavuzu'),
    ]), background=NOTE_BG, border=NOTE_LINE, title='Ayrıca'))


class GuideSpec:
    def __init__(self, file, title, label, lines, subtitle, story,
                 compact=False):
        self.file = file
        self.title = title
        self.label = label
        self.lines = lines
        self.subtitle = subtitle
        self.story = story
        self.compact = compact


GUIDES = {
    'tam': GuideSpec(
        'kan-tahlili-notu-ve-sohbette-diyet.pdf',
        'Kan Tahlili Notu ve Sohbette Diyet · Kullanım Kılavuzu',
        'KULLANIM KILAVUZU', ['Kan Tahlili Notu', 've Sohbette Diyet'],
        'Yeni özelliklerin ekran görüntüleriyle adım adım anlatımı',
        full_story),
    'kullanim': GuideSpec(
        'kan-tahlili-notu-kullanim.pdf',
        'Kan Tahlili Notu · Kısa Kullanım Kılavuzu',
        'KISA KULLANIM KILAVUZU', ['Kan Tahlili Notu'],
        'Doküman Kontrol\'de not yazma, tarih girme, düzenleme ve silme',
        basic_story, compact=True),
    'durumlar': GuideSpec(
        'kan-tahlili-notu-durumlar.pdf',
        'Kan Tahlili Notu · Hangi Durumda Ne Olur?',
        'KAN TAHLİLİ NOTU', ['Hangi durumda ne olur?'],
        'Notun ve danışanın verdiği tarihin hatırlatmalara etkisi',
        cases_story, compact=True),
}


def frame(frame_id, height):
    return Frame(MARGIN_X, MARGIN_BOTTOM, CONTENT_W, height, id=frame_id,
                 leftPadding=0, rightPadding=0, topPadding=0, bottomPadding=0)


def build(spec, shots_dir, out_dir):
    dates = Dates(read_today(shots_dir))
    os.makedirs(out_dir, exist_ok=True)
    out_path = os.path.join(out_dir, spec.file)
    doc = GuideDoc(
        out_path, pagesize=A4, title=spec.title, author='NGY App',
        subject=spec.subtitle, leftMargin=MARGIN_X, rightMargin=MARGIN_X,
        topMargin=MARGIN_TOP, bottomMargin=MARGIN_BOTTOM)
    doc.dates = dates
    doc.spec = spec
    if spec.compact:
        first = PageTemplate(
            id='first', onPage=draw_banner, frames=[frame(
                'first', PAGE_H - BANNER - 8 * mm - MARGIN_BOTTOM)])
    else:
        first = PageTemplate(
            id='cover', onPage=draw_cover, frames=[frame(
                'cover', PAGE_H - COVER_BAND - MARGIN_BOTTOM - 10 * mm)])
    doc.addPageTemplates([first, PageTemplate(
        id='page', onPage=draw_page,
        frames=[frame('page', PAGE_H - MARGIN_TOP - MARGIN_BOTTOM)])])
    guide = Guide(shots_dir, dates)
    if spec.compact:
        guide.add(NextPageTemplate('page'))
    spec.story(guide)
    doc.multiBuild(guide.story)
    return out_path


def main():
    parser = argparse.ArgumentParser(
        description='Kılavuz ekran görüntülerinden açıklamalı PDF\'ler '
                    'üretir.')
    parser.add_argument('--shots', default=DEFAULT_SHOTS)
    parser.add_argument('--out-dir', default=DEFAULT_OUT_DIR)
    parser.add_argument('--guide', action='append', choices=list(GUIDES),
                        help='Yalnızca bu kılavuzu üretir; birden çok kez '
                             'verilebilir. Verilmezse hepsi üretilir.')
    args = parser.parse_args()
    if not os.path.isdir(args.shots):
        sys.exit('Ekran görüntüsü klasörü yok: %s\nÖnce flutter test '
                 'test/guide_screenshots/guide_screenshots.dart '
                 'çalıştırın.' % args.shots)
    register_fonts()
    for name in args.guide or list(GUIDES):
        print(build(GUIDES[name], args.shots, args.out_dir))


if __name__ == '__main__':
    main()
