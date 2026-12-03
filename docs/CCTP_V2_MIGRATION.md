# Restore Base–Ethereum portfolio funding with CCTP V2

Circle disabled CCTP V1 burns on December 1, 2026. The existing Base messenger
returns `Burn token not supported`; changing SKY's swap route cannot repair it.
The runtime now blocks new V1 burns after that cutoff. Existing V1 burns keep
using their original message format, transmitter and permission until redeemed.

## Replacement bounds

`CctpV2BridgePermission` is deployed separately on Base and Ethereum. It allows:

- Native USDC only, between Base (domain 6) and Ethereum (domain 0).
- At most 1,000 USDC per transfer for this portfolio, with the Safe as recipient.
- Standard finality (2000), zero bridge fee, no hooks, open destination caller.
- Agent-managed USDC allowance only to the new messenger, capped at 1,000 USDC.
  This preserves the existing agent-managed model while removing infinite allowance
  for the new spender. Approval renewals and aggregate volume are not cumulatively capped.
- Mint completion only for the same Safe, domain pair and messenger, with the
  matching Standard message. Circle verifies its signature and rejects replay.

The runtime verifies the full attested message against the recorded burn, uses
V2's raw bytes32 nonce and `/v2/messages/{domain}?transactionHash=...`, and records
arrival only after the destination transmitter marks that nonce used. An
unavailable fee quote, nonzero Standard fee, incomplete route configuration, or
rejected burn preview produces no burn dispatch. No automatic fallback to Across.

Circle's contracts are upgradeable and transfers depend on its attestation service.
The new bespoke permission has automated boundary checks, not an independent audit.
Gas for deployments, registration, approvals, burns and mints is additional to the
zero bridge fee. Never label this migration active before registration and an
end-to-end transfer are confirmed.

## Fresh installations

Complete account setup first, then derive `.sail/portfolio.json` from `basket.json`
and the user's confirmed strategy. Retain the supplied `bridge.cctpV2` maps and
leave `bridge.cctpV2.permission` empty until the account's own permissions are
registered. Never copy a previous operator's addresses or state.

Follow the activation sequence below for both chains. The constructor includes
`localDomain` before `allowedDomains`; the preparation script supplies the exact
argument order. Its bounded USDC approval is part of the V2 bridge permission, so
no extra messenger approval permission is needed. Older bundled V1 registry and
approval examples do not apply to this route.

## Activation sequence

1. Run `npm run typecheck`, `npm test` and `forge test --root contracts`.
2. Prepare deployment arguments and boundary probes with
   `node scripts/prepare-cctp-v2.mjs /absolute/project/.sail`.
   Files go under the existing state's `runtime/cctp-v2/`; no live config is changed.
3. Refresh doctor checks, gas estimates and Sail's `permissionRegistrationFee()` on
   each chain. Fund the owner for deployments and the manager for registration and
   execution. Disclose the exact current costs and request wallet approval of the
   new targets and bounded approval authority before registration.
4. From the live project root, deploy `CctpV2BridgePermission` using the built
   artifact and `args-8453.json` or `args-1.json`, selecting the corresponding
   `CHAIN_ID` and `RPC_URL`. **Do not pass `--register` to deploy.**
5. Run `sailor mandate simulate --address <deployed> --calls <probes-file> --json`
   on each chain. All 39 probes must match. These checks cover permission boundaries;
   the synthetic mint probe does not constitute a Circle attestation.
6. Register each permission with the owner's wallet signature, then verify the
   actual `getPermissions()` result and immutable bounds on both chains. Sync the
   signed local mandate. Only then add `bridge.cctpV2` to the current portfolio:

   ```json
   {
     "messenger": {
       "8453": "0x28b5a0e9C621a5BadaA536219b3a228C8168cf5d",
       "1": "0x28b5a0e9C621a5BadaA536219b3a228C8168cf5d"
     },
     "transmitter": {
       "8453": "0x81D40F21F12A8F0E3252Bccb954D722d4c464B64",
       "1": "0x81D40F21F12A8F0E3252Bccb954D722d4c464B64"
     },
     "permission": {
       "8453": "<confirmed Base permission>",
       "1": "<confirmed Ethereum permission>"
     }
   }
   ```

   Merge this into the latest config; never overwrite unrelated portfolio changes.
   Keep the legacy messenger/transmitter/permission maps for old redemptions.
7. With explicit authorization to run, use the normal locked settle wrapper and
   verify approval, burn, destination mint and SKY purchase receipts. Check gas
   first. Do not retry a reverted bridge in an unbounded loop.
8. Revoke obsolete bridge permissions only after confirming there are no old
   unsettled burns and obtaining the owner's required signature. Old approval
   permissions may also cover active swaps and Across: do not revoke them wholesale.

## Evidence and operator state

The December 3 repair was prepared in `fix/sky-cctp-v2`. The live runtime guard was
applied separately on `fix/sky-cctp-v2-live` while retaining pre-existing local
edits. Live wallet addresses, deployment args, probes and cost estimates stay in
ignored `.sail/runtime/cctp-v2/`. Both live V2 permissions were subsequently deployed,
passed all 39 boundary probes per chain, and registered with owner signatures. The
route was activated and the portfolio settled after three ticks with every holding
in its configured band. That run needed no V2 transfer, so a complete live V2
burn-to-mint transfer remains unverified. The daily scheduler is unchanged.

## Authoritative references

- [Circle migration and December 1 cutoff](https://developers.circle.com/cctp/migration-from-v1-to-v2)
- [Canonical contract addresses](https://developers.circle.com/cctp/references/contract-addresses)
- [V2 contract interfaces](https://developers.circle.com/cctp/references/contract-interfaces)
- [Message format and nonce semantics](https://developers.circle.com/cctp/references/technical-guide)
- [Fees](https://developers.circle.com/cctp/concepts/fees)
