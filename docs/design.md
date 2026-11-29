# Aves Daemon Design Principles

Aves Daemon lets someone notice a small event in the world while staying with
the task at hand. A plane passes overhead. Rain picks up in Kyoto. A glance
should be enough to recognize what happened. Curiosity can do the rest.

## Give each playback one recognizable gesture

Choose a small visual anchor whose movement belongs to the event. In a flyover,
the plane crosses the screen edge and reveals the route in its wake. In a rain
shower, the first drop lands just below the icon. A ripple spreads from that
point as the city and rain message appear. Each gesture gives
the eye a place to start and leads it naturally to the summary.

## Let the viewer see the scene arrive

Give every animated illustration a visible entrance. Begin at an empty screen
edge or with one quiet anchor. Let an object enter, a line extend, or a shape
unfold to establish the scene before the main gesture takes over. A fade can
soften the entrance. The movement itself should show what arrives first and
how the next element follows. In the windsock illustration, the mast rises
and the loose fabric drops from its tip. Reeds appear along the bank before
the gust bends them. In the kite illustration, the reel rolls in and pays out
a slack line before the wind lifts the sail and pulls the line taut.

Review both a fresh playback and a replay from the first frame. At screen-edge
size, the first cue, the developing scene and the main gesture should each be
legible. Let the entrance flow into the summary at the event's own pace. With
Reduce Motion enabled, show the resting icon and complete summary immediately.

## Let the reader learn the panel once

Every event uses the same panel component. The panel owns its screen position,
width, icon slot, text baseline, and hover area. Each event supplies its gesture,
the order in which its fields appear, and its details. Someone who has learned
where to look for a flight can find the next rain summary in exactly the same
place. When details open below the summary, the line they were reading stays put.

## Give variation a cause and a boundary

An event can have several illustrations. The shared player chooses one of
the eligible illustrations with equal probability when a playback begins.
The choice lasts through the moving scene, hover and the resting icon, so
the viewer can follow the same object into the summary. For clearing after
rain, a folding umbrella, a sparrow leaving shelter and a rainbow all convey
the same observation. Event facts still determine details such as the
railway region, departure time and direction of the tide.

The Local build lists each playable illustration on one settings page. Use Replay
Last Preview to compare the same gesture with the same seed, or export it as a
GIF. The Test and Release builds use live event playback. Preview samples and
controls are compiled for Local.

In a rain shower, the first drop has a dependable landing point. Later drops
vary in timing and position, and each ripple begins where its own drop lands.
Leave visible space between the widest ripple and the icon. This gives each
shower its own rhythm while the words and the area that responds to the pointer
remain steady.

## Let the viewer choose how long to stay

The gesture settles into one readable line. Hovering holds the summary and
reveals details such as the aircraft model or the local observation time.
Moving away lets the event fade. When an event has a destination, a small text
link at the bottom of its details lets the reader follow it. Clicks anywhere
else pass through to the app underneath. Hovering preserves keyboard focus.
The same hover details are available with Reduce Motion enabled.

When reviewing a new event, try it while reading something else. Can you
recognize it out of the corner of your eye? If you lean in, is there one more
thing worth learning? If you keep reading, can the event pass on its own?

For Local playback previews and platform-specific behavior, see the [macOS client guide](../apps/macos/README.md).
