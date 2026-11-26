import { FlareUpdateController, UpdateUpdateApi, coreUpdateStates, type FlareUpdateInstaller } from "@flare-im/core-web-update";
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
    subscribe: coreUpdateStates(client.events),
    loginSucceeded: (listener) => client.events.onLoginSucceeded(listener),
    installer: installer(isInputEmpty),
    onError,
  });
}
