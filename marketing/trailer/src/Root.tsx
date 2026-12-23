import React from "react";
import { Composition } from "remotion";
import { FPS, totalFrames } from "./script";
import { Trailer, TrailerProps } from "./Trailer";
import { GpuCause, gpuTotalFrames } from "./GpuCause";
import { Release030, releaseTotalFrames } from "./Release030";
import { Release040, release040TotalFrames } from "./Release040";
import { Release070, release070TotalFrames } from "./Release070";

export const Root: React.FC = () => (
  <>
    <Composition id="Trailer" component={Trailer} durationInFrames={totalFrames} fps={FPS} width={1920} height={1080}
      defaultProps={{ voice: "none", music: false } satisfies TrailerProps} />
    <Composition id="GpuCause" component={GpuCause} durationInFrames={gpuTotalFrames} fps={FPS} width={1920} height={1080}
      defaultProps={{ music: true }} />
    <Composition id="Release030" component={Release030} durationInFrames={releaseTotalFrames} fps={FPS} width={1920} height={1080}
      defaultProps={{ music: true }} />
    <Composition id="Release040" component={Release040} durationInFrames={release040TotalFrames} fps={FPS} width={1920} height={1080}
      defaultProps={{ music: true }} />
    <Composition id="Release070" component={Release070} durationInFrames={release070TotalFrames} fps={FPS} width={1920} height={1080}
      defaultProps={{ music: true }} />
  </>
);
