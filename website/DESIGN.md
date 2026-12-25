# Vitals website: design brief

## The product

**What it does.** Vitals is a macOS menu bar app. The bar shows a 2-minute CPU graph, the CPU
temperature and memory use. Click it and you see which process or local dev server is to blame, and
stop it there: Force Quit for apps and commands, Kill for servers and containers.

**Who it is for.** Anyone with an Apple Silicon Mac who hears the fan and wants to know why. Developers
get the most from it: a command and everything it started count as one row, and dev servers are listed
by git repo and worktree.

**What makes it different.** macOS already has Force Quit and Activity Monitor, so the page has to say
what they do not do. Force Quit lists apps only, without a single reading: a stuck script, an old build or
a forgotten server never shows up in it. Activity Monitor does list those, one line per process, in a
window you have to go and open. No macOS window shows the chip's temperature, and none lists your dev
servers by project and port. Vitals keeps the readings in view, and is one click from the cause.

**What it looks and feels like.** Native. System font at 13 pt, 24 pt rows, a glass menu 340 pt
wide, monochrome symbols. Colour appears only when macOS reports a problem (orange, red), on the
Force Quit button (system blue) and on Kill (system red).

## What the code says, where it differs from the summary or README

- "Killing processes" is **Force Quit** in the System tab and **Kill** in Local Servers. The site
  uses each word where the app does.
- Top Apps is sorted by **memory** the first time you open it, and then remembers your choice. The
  demo is set to CPU, as if you had picked it before.
- The README pictures are mockups. The app has a different memory icon and no visible ⌘Q. The site
  follows the code, checked against offscreen renders of the real views.
- The CPU row is the whole machine (0 to 100%). Top Apps is per core, so 612% is about six cores.
- Building needs the macOS 27 SDK: `main.swift` uses `preferredImageVisibility`, which older SDKs do not
  have. The built app runs on macOS 13 or later. The site states both.
- There is no download yet. Installing means building from source, and the site says so.
- The repo has no licence file, so the site says "source on GitHub", not "open source".

## References

| Studied | What makes it work | What it gives Vitals |
|---|---|---|
| Calder, *Small Sphere and Heavy Sphere* (1932/33) | One heavy red ball on a line in an empty room. You feel the weight before you know what it is | One loaded object, a bare wall, nothing else competing |
| Calder, *Lobster Trap and Fish Tail* (1939) | Everything hangs from one line, so moving one part moves the rest | Every process hangs from the menu bar; drop one and the others swing |
| Bartosz Ciechanowski, *Mechanical Watch* | You understand each part because you can move it | The demo is worked by the visitor, never played as a video |
| Saul Bass, *Anatomy of a Murder* titles | A few flat shapes, one idea, hard edges | Hard edges between sections, very few elements |
| Playdate (play.date) | The object is the page. One confident colour, lit like a product photo | Real light and shadow on a painted wall |
| Hilfiker, Swiss railway clock | Black and white, with red only on the part that moves | Orange is reserved for the process causing trouble |
| World of Goo 2 | Structures sag, so you read load without any numbers | The bar bends by real beam maths, in proportion to load |
| Sleeve (replay.software), the one Mac app | Shows the app in place on a desktop, at a size you can read | The demo is a slice of a real desktop, not a floating panel |

## Three directions

1. **Dead weight.** Processes hang from the menu bar as cast-iron weights, sized by CPU share. The bar
   sags. Force quit one and it drops. (`design/direction-1.png`)
2. **The line-up.** Processes stand against a height chart like police suspects. The bold one I would
   not normally choose. (`design/direction-2.png`)
3. **Two minutes.** The whole page is the app's 60-sample graph, printed huge. (`design/direction-3.png`)

| | Fits Vitals | Memorable | Could be another product? |
|---|---|---|---|
| Dead weight | Yes: load, cause, removal and relief in one object, hung from the place the app lives | Yes, and you can touch it | No. It needs a menu bar and a process you can stop |
| The line-up | Finds the culprit, but nothing shows relief after | Yes | Mostly no, but the jokey tone fights a calm native app |
| Two minutes | Shows load, not action | Somewhat | **Yes, any monitoring tool. Rejected** |

**Chosen: Dead weight.** The first sketch used a glossy red ball on green and looked like a Christmas
ornament. The weight became a tapered cast-iron block with a ring, and the palette moved to blue and orange.

## System

**Palette**

| Name | Hex | Use |
|---|---|---|
| Wall | `#A9BCCB` | The painted wall. Page background |
| Wall, lit | `#DBE4EA` | Second surface |
| Wall, shaded | `#8EA4B6` | Lines and quiet shapes |
| Iron | `#1E2730` | Ordinary weights, dark surfaces |
| Ink | `#121C26` | Text |
| Hot | `#D64604` | **Only the thing causing the problem.** Never a button, link or decoration |

The rule for orange comes from the app, where colour appears only when something is wrong.

**Type.** Special Gothic Expanded One for headlines: wide, heavy, and like the lettering cast into
real weights. Special Gothic for text. The system font only inside the replica of the app.

**Layout.** Left aligned. One idea per section, hard colour edges between sections, no cards.

**Scale.** The area of a weight's face is its CPU share, everywhere on the page. Vitals' own weight is
drawn from a measurement: 6.7 CPU seconds in 10 minutes on an M4 with the menu closed, 1.1% of a core.

**The product comes first.** The weights are the effect, never the subject. The first screen is the app's
own menu bar item, live, on a bar that bends under the load. The menu starts closed, as it does on a Mac, and
a pointer shows where to click. Force quit something in it and its weight falls off the bar while the menu's
graph, temperature and memory come down.
An earlier version opened on a weight and a Force Quit card for Chrome. It hid the product, and showed
something macOS can already do.

**The load bends all of Vitals.** The open menu hangs from the bar and bends with it, moved by the same spring:
its outline follows the curve, its rows follow the slope. When the culprit is gone, bar and menu snap straight
together. Tried and dropped: an upright menu under a sloping bar, and a bar that went level for the menu. On a
narrow screen the menu is nearly as wide as the bar, so the bar gives up most of its bend while it is open, and
Force Quit closes the menu to show the weight falling.

**A problem is red.** The warning line, "Temperature · Hot" and their orange and red are the app's own. Two things
are only on this site, to make the cause plain at a glance: the red part of the CPU graph above 60%, and the red
figure of a row above 300%. The app draws both in white. The menu bar item stays monochrome, as in the app.

**The culprit.** Something with no window: `node build.mjs`, then `ffmpeg`, then `python3`, a different
one each time the demo is replayed. Not one language, and never an app, because the point is that
macOS's own Force Quit would not list it. Figures are examples, not measurements.

**The page.** Each section shows one thing Vitals does for you, with the app itself, or answers a doubt.

- *The menu bar item and its menu*, working, in the first screen.
- *Top Apps*, large. A stuck build with no window climbs past every app to the top.
- *The menu bar item*, enormous and empty, with room for three. Six tags hang from it on cords. The visitor pulls
  one and its reading lights up in the bar. Nothing is picked for them and nothing is ever disabled: a fourth takes
  the place of the oldest. (The app greys the others out at three. The Settings menu in the replica still does.)
  The same item is shown at its real size next to the heading, because the point of it is a quick look.
- *Local Servers.* A room, one whole Mac screen, in three beats that are the three things the tab is for. **The
  heap:** seven servers hang in a tangle with their backs to you, so you cannot tell what is running. **The
  stack:** Vitals opens, and as each project appears in its list the weights slide apart, turn to show their name
  and port, and settle on a hanger with the project's name. The one on an old branch that still has port 3000 is
  orange. **A free port:** Kill it, or any other, and it falls, its hanger tips, and a tag with the freed port
  hangs in its place. Pointing at a row in the menu turns its weight.
  Tried and dropped: a terminal with an error to read, and a new server that bounced off the old one. Both showed
  one mishap instead of the whole stack.
- *Light and dark*, with More Details open.
- *What it costs to run*, and how to install it.

Left out: how processes are grouped into rows, and a CPU graph as large as the wall. The first is an
implementation detail. The second looked like a shape, not a graph, to anyone who did not know.

**Words are for the product, movement is for the page.** The text under a heading says what Vitals does for you. It
never tells the visitor what to click, never describes the page, and never changes while they play. What can be used
is shown without words: a ring and a pointer that presses the control, or pulls the first cord with the cord moving
in its hand. It steps aside when the visitor's own pointer comes near, and is a fingertip on touch screens. The
result shows in the picture (a weight falls, a tag says "3000 free"), and only a screen reader hears it as a
sentence. Every demo has the same quiet Replay. Tried and dropped: instruction bubbles beside the pointer and captions
that followed along. They made the page feel like a product tour.

A heading names what you get, never a task. "Free any port" was dropped from Local Servers because it asked for
something without a reason. The reason is in the text: an old server still holds the port you need.

**Fit.** From 900 px wide every section is exactly as tall as the window, down to 1280 × 680, so there is one clear
place to stop at each and never half of the next. A scroll that ends almost on a section goes the last little way
(`Settle.tsx`, off with reduced motion). It never pulls back someone who is leaving, which CSS scroll snapping did. Padding, headings, rope
lengths and weights are sized from the window's height as well as its width, so no size is tuned by hand. Phones
scroll freely.

**Pictures.** `public/weight.webp`, `iron.webp` and `floor.webp` are rendered from the hero's 3D models by
`tools/stills.tsx`. `share.png` is a screenshot of the hero.

**Theme.** One theme. The wall is a place, not a colour scheme.

**Motion.** Things move because of load. One opening moment: the weight lands on its rope and the bar bends.
After that, only in answer to the visitor. The bar is a stiff, well damped spring: it moves once, passes
its mark slightly, and stays. The small weights swing on for a moment, but nothing pushes the bar a second
time. The scene stops drawing when it comes to rest, because a page about CPU use should not waste any.
With reduced motion, states change without the swing.

**Voice.** Say what Vitals does for you, in the app's own words. Headings never talk about macOS or other apps. No slogans that would fit another product.
