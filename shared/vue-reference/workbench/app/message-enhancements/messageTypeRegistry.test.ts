import { describe, expect, it } from "vitest";
import { composerActions } from "./messageTypeRegistry";

function build(op: string, params: Record<string, unknown>) {
  const action = composerActions.find((candidate) => candidate.op === op);
  if (!action) throw new Error(`no composer action ${op}`);
  return action.buildRequest(params, []).params;
}

describe("composer media requests", () => {
  it("names each picked file as the local source send uploads", () => {
    expect(build("create_image", { sourcePath: "data:image/png;name=a.png;size=1;base64,AA==" }).pendingUploads)
      .toEqual([{ kind: "blob", value: "data:image/png;name=a.png;size=1;base64,AA==" }]);
    expect(build("create_file", { sourcePath: "content://media/1" }).pendingUploads)
      .toEqual([{ kind: "uri", value: "content://media/1" }]);
    expect(build("create_video", { sourcePath: "C:\\clips\\a.mp4" }).pendingUploads)
      .toEqual([{ kind: "path", value: "C:\\clips\\a.mp4" }]);
    expect(build("create_image_group", { imageSources: [{ sourcePath: "/tmp/a.png" }, { sourcePath: "blob:x" }] }).pendingUploads)
      .toEqual([{ kind: "path", value: "/tmp/a.png" }, { kind: "blob", value: "blob:x" }]);
  });

  it("uploads nothing for a media id typed into the form", () => {
    const params = build("create_audio", { audioId: "media-1" });
    expect(params.pendingUploads).toEqual([]);
    expect((params.data as { audioId: string }).audioId).toBe("media-1");
  });
});
