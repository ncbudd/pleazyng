import type {KeplerTurboModule} from '@amazon-devices/keplerscript-turbomodule-api';
import {TurboModuleRegistry} from '@amazon-devices/keplerscript-turbomodule-api';

export interface PleazyngPrivateNetwork extends KeplerTurboModule {
  request: (json: string) => Promise<string>;
}

export default TurboModuleRegistry.getEnforcing<PleazyngPrivateNetwork>('PleazyngPrivateNetwork');
