import { SuiTxBlock } from '@scallop-io/sui-kit';
import { protocolTxBuilder } from 'contracts/protocol';
import { buildMultiSigTx } from './multi-sig';

// TODO: set the liquidator bot addresses before running.
// Adding addresses changes nothing until the whitelist is turned on (set-liquidator-whitelist.ts).
const liquidatorAddresses: string[] = [];

async function addWhitelistedLiquidators() {
    if (liquidatorAddresses.length === 0) {
        throw new Error('Set liquidatorAddresses before running');
    }
    const tx = new SuiTxBlock();
    for (const address of liquidatorAddresses) {
        protocolTxBuilder.addWhitelistedLiquidator(tx, address);
    }
    const txBytes = await buildMultiSigTx(tx);
    console.log(txBytes)
}

addWhitelistedLiquidators().then(console.log);
