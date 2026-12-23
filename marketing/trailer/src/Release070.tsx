// Activity+ 0.7.0: every reading on one timeline. All frames are the real app on an M1 Max (23.12.2026), written by
// ACTIVITYPLUS_FILM=tour: the crosshair and the ⌘K search are recorded frame by frame, not drawn over a still.
import React from "react";
import { AbsoluteFill, Audio, Img, Sequence, interpolate, spring, staticFile, useCurrentFrame, useVideoConfig, Easing } from "remotion";
import { Backdrop, Title, fadeOut, BLUE, VIOLET, INK, DIM, BG, clamp, fontFamily, mono } from "./Trailer";

const SHADOW = "0 60px 140px rgba(0,0,0,0.6), 0 0 0 1px rgba(255,255,255,0.12)";
const ease = { ...clamp, easing: Easing.inOut(Easing.cubic) } as const;

export const release070Scenes = [
  { id: "hook", frames: 105 },
  { id: "timeline", frames: 285 },
  { id: "search", frames: 210 },
  { id: "pages", frames: 195 },
  { id: "lighter", frames: 150 },
  { id: "end", frames: 150 },
] as const;
type SceneID = (typeof release070Scenes)[number]["id"];
export const release070TotalFrames = release070Scenes.reduce((sum, s) => sum + s.frames, 0);
const start = (id: SceneID) => {
  let at = 0;
  for (const s of release070Scenes) { if (s.id === id) return at; at += s.frames; }
  return at;
};

const Line: React.FC<{ text: string; from: number; to?: number; style: React.CSSProperties; size?: number; color?: string }> =
  ({ text, from, to = 1e6, style, size = 40, color = INK }) => {
    const frame = useCurrentFrame();
    const shown = interpolate(frame, [from, from + 14], [0, 1], clamp) * interpolate(frame, [to - 10, to], [1, 0], clamp);
    return (
      <div style={{ position: "absolute", fontFamily, fontSize: size, fontWeight: 600, letterSpacing: -size * 0.015, color, opacity: shown,
        transform: `translateY(${(1 - interpolate(frame, [from, from + 14], [0, 1], ease)) * 14}px)`, ...style }}>{text}</div>
    );
  };

const HookScene: React.FC<{ frames: number }> = ({ frames }) => {
  const frame = useCurrentFrame();
  return (
    <AbsoluteFill style={{ justifyContent: "center", alignItems: "center", flexDirection: "column", gap: 30, opacity: fadeOut(frame, frames) }}>
      <Title text="Something slowed your Mac down." size={92} />
      <Title text="Now you can point at the moment." size={64} weight={600} gradient delay={34} />
    </AbsoluteFill>
  );
};

// Image pixels of the Overview render (2400 × 1600): the recorder card and the curves inside it.
const CARD = { x: 537, y: 258, w: 1792 };
const CURVE = { x0: 1052, x1: 1934 };

const TimelineScene: React.FC<{ frames: number }> = ({ frames }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const rise = spring({ frame, fps, config: { damping: 200 } });
  const zoom = interpolate(frame, [50, 95], [0, 1], ease);
  const scale = interpolate(zoom, [0, 1], [1440 / 2400, 0.95]);
  const left = interpolate(zoom, [0, 1], [240, (1920 - CARD.w * 0.95) / 2 - CARD.x * 0.95]);
  const top = interpolate(zoom, [0, 1], [60, 70 - CARD.y * 0.95]);
  const step = Math.max(0, Math.min(119, frame - 120));
  const t = step / 119;
  const p = 0.97 - 0.75 * (t * t * (3 - 2 * t));
  const sweeping = frame >= 118;
  const src = sweeping ? `v070/sweep/${String(step).padStart(3, "0")}.jpg` : "v070/overview.jpg";
  const cursor = interpolate(frame, [100, 118], [0, 1], ease);
  const x = left + (CURVE.x0 + (CURVE.x1 - CURVE.x0) * p) * scale + (1 - cursor) * 160;
  const y = top + 640 * scale + (1 - cursor) * 220;
  return (
    <AbsoluteFill style={{ opacity: fadeOut(frame, frames) }}>
      <div style={{ position: "absolute", left, top, width: 2400 * scale, height: 1600 * scale, borderRadius: 18 * (1 - zoom), overflow: "hidden",
        boxShadow: SHADOW, opacity: rise, transform: `translateY(${(1 - rise) * 50}px)` }}>
        <Img src={staticFile(src)} style={{ width: "100%", display: "block" }} />
      </div>
      <svg width={38} height={54} viewBox="0 0 19 27" style={{ position: "absolute", left: x, top: y, opacity: cursor, filter: "drop-shadow(0 4px 8px rgba(0,0,0,0.6))" }}>
        <path d="M1 1 L1 21 L6 16.5 L9.3 24.5 L12.6 23.1 L9.3 15.3 L16 15 Z" fill="#000" stroke="#fff" strokeWidth={1.5} strokeLinejoin="round" />
      </svg>
      <div style={{ position: "absolute", left: 0, right: 0, bottom: 0, height: 330, opacity: zoom,
        background: `linear-gradient(transparent, ${BG} 62%)` }} />
      <Line text="Every reading on one shared time axis." from={78} to={148} style={{ width: "100%", textAlign: "center", bottom: 62 }} size={46} />
      <Line text="Point at a moment. See what everything did right then." from={150} style={{ width: "100%", textAlign: "center", bottom: 62 }} size={46} />
    </AbsoluteFill>
  );
};

const Key: React.FC<{ label: string; at: number }> = ({ label, at }) => {
  const frame = useCurrentFrame();
  const down = interpolate(frame, [at, at + 4, at + 10], [0, 1, 0], clamp);
  return (
    <div style={{ width: 84, height: 84, borderRadius: 18, display: "flex", alignItems: "center", justifyContent: "center", fontFamily: "-apple-system, system-ui",
      fontSize: 42, fontWeight: 500, color: INK, background: "linear-gradient(#3a3b44, #25262d)", border: "1px solid rgba(255,255,255,0.18)",
      boxShadow: `0 ${8 - 6 * down}px 0 #15161b, 0 20px 40px rgba(0,0,0,0.5)`, transform: `translateY(${6 * down}px)` }}>{label}</div>
  );
};

const SearchScene: React.FC<{ frames: number }> = ({ frames }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const rise = spring({ frame, fps, config: { damping: 200 } });
  const typed = Math.max(0, Math.min(7, Math.floor((frame - 52) / 7) + 1));
  const src = frame < 34 ? "v070/overview.jpg" : frame < 52 ? "v070/search-0.jpg" : `v070/search-${typed}.jpg`;
  const opened = interpolate(frame, [124, 126], [0, 1], clamp);
  const w = 1700, s = w / 2400;
  return (
    <AbsoluteFill style={{ opacity: fadeOut(frame, frames) }}>
      <div style={{ position: "absolute", left: 110, top: 78, display: "flex", alignItems: "center", gap: 18 }}>
        <Key label="⌘" at={22} /><Key label="K" at={26} />
        <div style={{ width: 22 }} />
        <Title text="finds pages, apps and actions." size={64} align="left" delay={6} />
      </div>
      <div style={{ position: "absolute", left: 110, top: 240, width: w, height: 974 * s, borderRadius: 18, overflow: "hidden", boxShadow: SHADOW,
        background: "rgb(50,50,50)", opacity: rise, transform: `translateY(${(1 - rise) * 50}px)` }}>
        <Img src={staticFile(src)} style={{ width: "100%", display: "block" }} />
        <Img src={staticFile("v070/page-storage.jpg")} style={{ position: "absolute", left: 0, top: 0, width: "100%", opacity: opened }} />
      </div>
      <Line text="Type a few letters and press Return." from={136} style={{ left: 110, bottom: 52 }} size={36} color={DIM} />
    </AbsoluteFill>
  );
};

const PagesScene: React.FC<{ frames: number }> = ({ frames }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const rise = spring({ frame, fps, config: { damping: 200 } });
  const w = 1240, s = w / 2400;
  const at = [0, 62, 112];
  // The tab bar in the page renders.
  const tabs = { x: 1138, y: 138, w: 608, h: 56 };
  const ring = spring({ frame: frame - 36, fps, config: { damping: 14 } });
  return (
    <AbsoluteFill style={{ opacity: fadeOut(frame, frames) }}>
      <div style={{ position: "absolute", left: 90, top: 126, width: w, height: 1600 * s, borderRadius: 18, overflow: "hidden", boxShadow: SHADOW,
        opacity: rise, transform: `translateY(${(1 - rise) * 50}px)` }}>
        {["page-history", "page-sessions", "page-weekly"].map((page, i) => (
          <Img key={page} src={staticFile(`v070/${page}.jpg`)} style={{ position: "absolute", left: 0, top: 0, width: "100%",
            opacity: i === 0 ? 1 : interpolate(frame, [at[i], at[i] + 8], [0, 1], clamp) }} />
        ))}
        <div style={{ position: "absolute", left: tabs.x * s - 10, top: tabs.y * s - 10, width: tabs.w * s + 20, height: tabs.h * s + 20, borderRadius: 14,
          border: `3px solid ${BLUE}`, boxShadow: `0 0 36px ${BLUE}88`, opacity: Math.min(1, ring), transform: `scale(${0.92 + 0.08 * ring})` }} />
      </div>
      <div style={{ position: "absolute", left: 1390, top: 300, width: 460 }}>
        <Title text="Less to look through." size={68} align="left" delay={8} />
      </div>
      <Line text="Related pages share one entry in the sidebar." from={36} style={{ left: 1390, top: 500, width: 450, lineHeight: 1.3 }} size={34} color={DIM} />
      <Line text="Color marks data, not headings." from={80} style={{ left: 1390, top: 640, width: 450, lineHeight: 1.3 }} size={34} color={DIM} />
    </AbsoluteFill>
  );
};

const LighterScene: React.FC<{ frames: number }> = ({ frames }) => {
  const frame = useCurrentFrame();
  const full = 1180;
  const rows = [
    { name: "0.6", value: 15, at: 22, color: "rgba(245,246,250,0.35)" },
    { name: "0.7", value: 4, at: 46, color: BLUE },
  ];
  return (
    <AbsoluteFill style={{ opacity: fadeOut(frame, frames) }}>
      <div style={{ position: "absolute", left: 200, top: 210 }}><Title text="Lighter on your Mac, too." size={84} align="left" /></div>
      {rows.map((r, i) => {
        const p = interpolate(frame, [r.at, r.at + 30], [0, 1], { ...clamp, easing: Easing.out(Easing.cubic) });
        return (
          <div key={r.name} style={{ position: "absolute", left: 200, top: 420 + i * 170, display: "flex", alignItems: "center", gap: 34,
            opacity: interpolate(frame, [r.at - 8, r.at], [0, 1], clamp), fontFamily, color: INK }}>
            <div style={{ width: 90, fontSize: 44, fontWeight: 600, color: DIM }}>{r.name}</div>
            <div style={{ width: Math.max(8, (r.value / 15) * full * p), height: 92, borderRadius: 16, background: r.color }} />
            <div style={{ fontSize: 68, fontWeight: 700, fontVariantNumeric: "tabular-nums" }}>{Math.round(r.value * p)} %</div>
          </div>
        );
      })}
      <Line text="CPU use of Activity+ with its window open, in percent of one core. Measured on an M1 Max." from={78} style={{ left: 200, top: 800 }} size={30} color={DIM} />
    </AbsoluteFill>
  );
};

const EndScene: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const icon = spring({ frame, fps, config: { damping: 12, mass: 0.9 } });
  return (
    <AbsoluteFill style={{ justifyContent: "center", alignItems: "center", flexDirection: "column" }}>
      <Img src={staticFile("icon.png")} style={{ width: 190, height: 190, transform: `scale(${icon})`, filter: "drop-shadow(0 30px 60px rgba(79,125,255,0.45))" }} />
      <div style={{ height: 24 }} />
      <Title text="Activity+ 0.7" size={112} weight={800} delay={10} />
      <div style={{ height: 50 }} />
      <div style={{ fontFamily, fontSize: 44, fontWeight: 700, opacity: interpolate(frame, [38, 56], [0, 1], clamp),
        backgroundImage: `linear-gradient(90deg, ${BLUE}, ${VIOLET})`, WebkitBackgroundClip: "text", color: "transparent" }}>activityplus.xyz</div>
      <div style={{ fontFamily: mono, fontSize: 26, color: INK, marginTop: 18, padding: "10px 20px", borderRadius: 10,
        background: "rgba(255,255,255,0.08)", opacity: interpolate(frame, [52, 70], [0, 1], clamp) }}>brew install robbyczgw-cla/tap/activity-plus</div>
      <div style={{ fontFamily, fontSize: 24, color: DIM, marginTop: 18, opacity: interpolate(frame, [62, 80], [0, 1], clamp) }}>
        Free and open source, for Apple silicon and Intel Macs with macOS 15 or later
      </div>
    </AbsoluteFill>
  );
};

const component = (id: SceneID, frames: number): React.ReactNode => {
  switch (id) {
    case "hook": return <HookScene frames={frames} />;
    case "timeline": return <TimelineScene frames={frames} />;
    case "search": return <SearchScene frames={frames} />;
    case "pages": return <PagesScene frames={frames} />;
    case "lighter": return <LighterScene frames={frames} />;
    case "end": return <EndScene />;
  }
};

export const Release070: React.FC<{ music: boolean }> = ({ music }) => {
  const frame = useCurrentFrame();
  const { durationInFrames } = useVideoConfig();
  const volume = interpolate(frame, [0, 20, durationInFrames - 45, durationInFrames], [0, 0.8, 0.8, 0], clamp);
  return (
    <AbsoluteFill style={{ background: BG }}>
      <Backdrop />
      {release070Scenes.map((s) => (
        <Sequence key={s.id} from={start(s.id)} durationInFrames={s.frames}>{component(s.id, s.frames)}</Sequence>
      ))}
      {music && <Audio src={staticFile("audio/music.mp3")} volume={() => volume} />}
    </AbsoluteFill>
  );
};
