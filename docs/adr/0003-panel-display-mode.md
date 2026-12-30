# Display mode "panel": the computer renders, the phone shows pictures

A view-only dashboard on the panel does not need a browser on the phone. In the Panel mode a computer
renders the whole screen and serves it as PNG; a small pygame program on the phone fetches the newest
picture every few seconds and draws it with KMS/DRM (or the framebuffer). Decided on 2026-12-28.

## Considered options
- **Kiosk with cage and Chromium** (docs/kiosk.md): kept as the mode for pages people touch. For a
  dashboard it costs several hundred MB of memory and steady CPU next to the server's other work.
- **A native dashboard on the phone** (pygame drawing the widgets itself): light, but every new card is
  Python code, and the look is far behind what HTML and CSS give.
- **The computer renders, the phone shows pictures** (chosen): the phone needs about 50 MB and almost no
  CPU, the look is made with HTML on the computer, and the phone holds no logic about what is shown.

## Consequences
- A third Display mode. It provides `vsmart-zangyapro-display=1` like the others and follows the
  kiosk contract where it applies: own user, memory limit, address in a file under `/home`. Unlike a
  kiosk it also runs without the address, because it is what keeps the panel dark.
- The panel is dark unless the computer answers, so it is off whenever that computer is off.
- Each picture is about 200 KB; at one every 3 s that is about 240 MB per hour while lit. Over a relayed
  Tailscale link that is noticeable; on the same network it is not.
- Touch is not used.
