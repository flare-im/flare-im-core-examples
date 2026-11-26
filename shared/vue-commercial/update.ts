import { FlareUpdateController, UpdateUpdateApi, type FlareUpdateInstaller } from "@flare-im/core-web-update";
import type { DefaultFlareImClient } from "@flare-im/sdk/adapter/defaultFlareImClient";
import type { FlareImClient } from "@flare-im/sdk/api";
import type { CreateUpdateController } from "../vue-reference/workbench/app/state/update";

export function commercialUpdateController(
  client: FlareImClient,
  installer: (isInputEmpty: () => boolean) => FlareUpdateInstaller,
): CreateUpdateController {
  return (isInputEmpty, onError) => new FlareUpdateController({
    // `update.*` belongs to the update runtime: it goes through the core bridge, not the core client's API.
    api: new UpdateUpdateApi((client as DefaultFlareImClient).bridge),
    // shortcut: the Core TypeScript SDK hands no `extension.event` (where `update.state` arrives) to its
    // listeners yet, so the controller follows the state through its own reads; subscribe once it does.
    subscribe: () => () => {},
    loginSucceeded: (listener) => client.events.onLoginSucceeded(listener),
    installer: installer(isInputEmpty),
    onError,
  });
}
