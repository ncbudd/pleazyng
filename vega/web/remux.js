// SPDX-License-Identifier: GPL-3.0-or-later
import {BlobSource, BufferTarget, Conversion, Input, MPEG_TS, Mp4OutputFormat, Output} from "mediabunny";

export async function remux(ts) {
  const input = new Input({source:new BlobSource(ts),formats:[MPEG_TS]});
  try {
    const video = await input.getPrimaryVideoTrack(), audio = await input.getPrimaryAudioTrack();
    if (!video || await video.getCodec() !== "avc" || (audio && await audio.getCodec() !== "aac"))
      throw new Error("Use AVC and AAC");
    const target = new BufferTarget();
    const output = new Output({target,format:new Mp4OutputFormat({fastStart:false})});
    const job = await Conversion.init({input,output,tracks:"primary"});
    if (!job.isValid || job.discardedTracks.length > 0) throw new Error("Unsupported tracks");
    await job.execute();
    if (!target.buffer?.byteLength) throw new Error("No output");
    return new Blob([target.buffer],{type:"video/mp4"});
  } finally { input.dispose(); }
}
