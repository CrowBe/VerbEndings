"""Draw the Subject Expression flipbooks with Pycairo. Run from any directory."""
from math import cos, pi, radians, sin, tau
from pathlib import Path

import cairo


TILE = 160
FRAMES = 12
VERBS = (
    ("burn", "ff6a3d"), ("shield", "35bceb"), ("grow", "66c95a"),
    ("stretch", "d45ac7"), ("roll", "4169d8"), ("jump", "f2c94c"),
    ("bounce", "ff7db5"), ("freeze", "a8e8e8"), ("rewind", "8067d8"),
)


class Cel:
    def __init__(self, ctx, colour, progress):
        self.ctx = ctx
        self.colour = tuple(int(colour[i:i + 2], 16) / 255 for i in (0, 2, 4))
        self.t = progress
        self.out = 1 - (1 - progress) ** 2
        self.ink = tuple(c * 0.46 for c in self.colour)
        self.light = tuple(c * 0.22 + 0.78 for c in self.colour)

    def stroke(self, width):
        ctx = self.ctx
        for size, colour in [(width + 1.8, self.ink), (width, self.colour),
                             (width * 0.36, self.light)]:
            ctx.set_line_width(size)
            ctx.set_source_rgb(*colour)
            ctx.stroke_preserve()
        ctx.new_path()

    def fill(self):
        ctx = self.ctx
        ctx.set_source_rgb(*self.colour)
        ctx.fill_preserve()
        ctx.set_line_width(1.25)
        ctx.set_source_rgb(*self.ink)
        ctx.stroke()

    def shine(self, x, y, r):
        ctx = self.ctx
        ctx.move_to(x, y - r)
        ctx.curve_to(x + r * .12, y - r * .20, x + r * .20, y - r * .12, x + r * .63, y)
        ctx.curve_to(x + r * .20, y + r * .12, x + r * .12, y + r * .20, x, y + r)
        ctx.curve_to(x - r * .12, y + r * .20, x - r * .20, y + r * .12, x - r * .63, y)
        ctx.curve_to(x - r * .20, y - r * .12, x - r * .12, y - r * .20, x, y - r)
        ctx.set_source_rgb(*self.light)
        ctx.fill()

    def arc(self, x, y, rx, ry, start, end, width):
        ctx = self.ctx
        ctx.save()
        ctx.translate(x, y)
        ctx.scale(rx, ry)
        ctx.arc(0, 0, 1, radians(start), radians(end))
        ctx.restore()
        self.stroke(width)

    def line(self, points, width):
        ctx = self.ctx
        ctx.move_to(*points[0])
        for point in points[1:]:
            ctx.line_to(*point)
        self.stroke(width)

    def burn(self):
        ctx = self.ctx
        for i, (x, y, size) in enumerate([(-34, 20, 1), (31, 14, 1.14), (-19, -24, .66),
                                          (9, -40, .84), (42, -18, .59), (-45, -14, .55)]):
            ctx.save()
            ctx.translate(x * (.78 + .60 * self.out), y - 21 * self.t)
            k = size * (.78 + .36 * sin(pi * self.t)) * (1 - .62 * self.t)
            ctx.scale(k, k)
            ctx.rotate(.12 * sin(i + 5 * self.t))
            ctx.move_to(-3, 10)
            ctx.curve_to(-15, 4, -8, -6, -5, -12)
            ctx.curve_to(-7, -3, 0, -3, 1, -20)
            ctx.curve_to(9, -12, 2, -5, 8, -7)
            ctx.curve_to(13, 0, 9, 12, -3, 10)
            self.fill()
            self.shine(0, 3, 6)
            ctx.restore()
        self.arc(0, 25, 33 + 25 * self.out, 7 + 5 * self.out, 18, 162, 2)

    def shield(self):
        ctx = self.ctx
        r = 39 + 18 * self.out
        for side in (-1, 1):
            ctx.save()
            ctx.scale(side, 1)
            ctx.move_to(r * .49, -r * .85)
            ctx.curve_to(r * .63, -r * .72, r * .82, -r * .66, r, -r * .64)
            ctx.curve_to(r * 1.05, -r * .08, r * .96, r * .42, r * .60, r * .66)
            ctx.curve_to(r * .92, r * .17, r * .88, -r * .34, r * .87, -r * .53)
            ctx.close_path()
            self.fill()
            self.arc(0, -3, r + 4, r + 4, -34, 20 + self.out * 16, 1.8)
            self.shine(r * .82, -r * .57, 6)
            ctx.restore()

    def grow(self):
        r = 23 + self.out * 35
        for side in (-1, 1):
            for up in (-1, 1):
                x, y = side * r, up * r * .83
                self.line([(x - side * 15, y), (x, y), (x, y - up * 15)], 5)
                self.line([(x - side * 5, y + up * 5), (x + side * 5, y + up * 5),
                           (x + side * 5, y - up * 5)], 1.7)
                self.shine(x - side * 13, y - up * 10, 4)
        self.arc(0, 32, r * .92, 7, 12, 168, 2)

    def stretch(self):
        ctx = self.ctx
        ctx.save()
        ctx.rotate(-.27)
        for side in (-1, 1):
            x = side * (34 + 26 * self.out)
            self.line([(x - 24 * side, 0), (x, 0)], 4)
            for shift in (0, 9):
                a = x - side * shift
                self.line([(a - 7 * side, -9), (a, 0), (a - 7 * side, 9)], 3.5)
            self.line([(x - side * 32, 11), (x - side * 18, 11)], 1.8)
            self.shine(x - side * 18, -14, 5)
        ctx.restore()

    def roll(self):
        ctx = self.ctx
        for turn in (0, pi):
            ctx.save()
            ctx.rotate(turn + 2.9 * self.out)
            r = 37 + 14 * self.out
            self.arc(0, 0, r, r * .89, -120, 10, 5)
            self.arc(0, 0, r + 7, r * .89 + 7, -102, -48, 2)
            self.line([(r + 5, 1), (r - 1, 11), (r - 9, 2)], 4)
            ctx.restore()

    def jump(self):
        for x, delay in [(-37, 0), (32, .22), (46, .44)]:
            y = 39 - 44 * self.out + 9 * sin(delay * tau)
            self.line([(x, y + 19 - 9 * self.t), (x, y - 14)], 4 if delay < .4 else 2)
            self.shine(x, y - 19, 6)
        y = -53 - 13 * self.out
        for offset in (0, 9):
            self.line([(-11, y + offset + 6), (0, y + offset - 3),
                       (11, y + offset + 6)], 3.5)
        self.arc(0, 31 + 15 * self.out, 30 + 14 * self.out, 5, 0, 355, 2)

    def bounce(self):
        ctx = self.ctx
        for i in range(2):
            phase = (self.t + .30 * i) % 1
            self.arc(0, 35 + 9 * phase, 21 + 41 * phase, 4 + 6 * phase, 0, 357, 3 - phase)
        y = -39 - 11 * abs(sin(tau * self.t))
        ctx.move_to(-20, y + 2)
        ctx.curve_to(-13, y + 2, -15, y - 9, -9, y - 9)
        ctx.curve_to(-3, y - 9, -2, y + 9, 4, y + 9)
        ctx.curve_to(10, y + 9, 9, y - 3, 17, y - 3)
        self.stroke(3.5)
        self.shine(39, 17 - 6 * sin(tau * self.t), 6)

    def freeze(self):
        ctx = self.ctx
        for i in range(6):
            a = i * tau / 6 + .19
            r = 32 + 22 * self.out
            ctx.save()
            ctx.translate(sin(a) * r, cos(a) * r)
            ctx.rotate(a * .3 + .18 * self.out)
            s = (1.0 if i % 2 else .74) * (1 - .28 * self.t)
            ctx.scale(s, s)
            for branch in range(6):
                ctx.rotate(tau / 6)
                self.line([(0, 0), (0, -11)], 2.5)
                self.line([(-3.6, -7.8), (0, -5.4), (3.6, -7.8)], 1.8)
            ctx.restore()

    def rewind(self):
        ctx = self.ctx
        r = 41 + 11 * self.out
        self.arc(0, 0, r, r, 168 - self.out * 105, 354 - self.out * 31, 3.7)
        for i in range(6):
            a = (i + 1) * pi / 7
            self.line([(r * .90 * cos(a), -r * .90 * sin(a)),
                       (r * .80 * cos(a), -r * .80 * sin(a))], 2)
        for i in range(2):
            x = 2 - 9 * self.out - 12 * i
            self.line([(x + 6, -r - 5), (x - 1, -r + 1), (x + 6, -r + 7)], 3.6)
        for i in range(2):
            y = 18 + i * 9
            ctx.move_to(29 - 18 * self.out, y)
            ctx.curve_to(45, y - 12, 55, y + 3, 62 - 6 * i, y - 4)
            self.stroke(3 - i)


def main():
    atlas = cairo.ImageSurface(cairo.FORMAT_ARGB32, TILE * FRAMES, TILE * len(VERBS))
    ctx = cairo.Context(atlas)
    ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    ctx.set_line_join(cairo.LINE_JOIN_ROUND)
    for row, (name, colour) in enumerate(VERBS):
        for frame in range(FRAMES):
            ctx.save()
            ctx.translate((frame + .5) * TILE, (row + .5) * TILE)
            progress = frame / (FRAMES - 1)
            ctx.push_group()
            cel = Cel(ctx, colour, progress)
            getattr(cel, name)()
            ctx.pop_group_to_source()
            ctx.paint_with_alpha(min(1, (1 - progress) * 3.2))
            ctx.restore()
    target = Path(__file__).resolve().parents[2] / "exports/vfx/droplet_expressions.png"
    atlas.write_to_png(str(target))


if __name__ == "__main__":
    main()
