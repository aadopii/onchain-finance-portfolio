import { encodeFunctionData, parseAbi, type Address, type Hex } from "viem";

// Circle's canonical EVM ABI: https://developers.circle.com/cctp/references/contract-interfaces
export const CCTP_V1_BURN_CUTOFF = Date.parse("2026-12-01T00:00:00Z") / 1000;
export const CCTP_V2_BURN_ABI = parseAbi([
  "function depositForBurn(uint256 amount,uint32 destinationDomain,bytes32 mintRecipient,address burnToken,bytes32 destinationCaller,uint256 maxFee,uint32 minFinalityThreshold)",
]);
export const ZERO_BYTES32 = `0x${"0".repeat(64)}` as Hex;
export function addressWord(address: string): Hex {
  return `0x${address.slice(2).toLowerCase().padStart(64, "0")}`;
}
export function cctpV2Burn(amount: bigint, domain: number, safe: Address, usdc: Address): Hex {
  return encodeFunctionData({ abi: CCTP_V2_BURN_ABI, functionName: "depositForBurn",
    args: [amount, domain, addressWord(safe), usdc, ZERO_BYTES32, 0n, 2000] });
}

// V2 uses a raw bytes32 nonce at offset 12, unlike V1's hash(domain, uint64 nonce).
// Match the complete signed burn, not just the first message returned by the API.
export function verifiedV2Nonce(message: string, expected: {
  sourceDomain: number; destinationDomain: number; sourceMessenger: string;
  destinationMessenger: string; safe: string; burnToken: string; amount: bigint;
}): Hex | null {
  if (!/^0x[0-9a-fA-F]{752}$/.test(message)) return null; // 148-byte header + 228-byte body; no hooks
  const hex = message.slice(2).toLowerCase();
  const field = (offset: number, bytes: number) => hex.slice(offset * 2, (offset + bytes) * 2);
  const uint = (offset: number, bytes: number) => BigInt(`0x${field(offset, bytes)}`);
  const word = (offset: number, value: string) => `0x${field(offset, 32)}` === addressWord(value);
  if (uint(0, 4) !== 1n || uint(148, 4) !== 1n ||
      uint(4, 4) !== BigInt(expected.sourceDomain) ||
      uint(8, 4) !== BigInt(expected.destinationDomain) ||
      !word(44, expected.sourceMessenger) || !word(76, expected.destinationMessenger) ||
      uint(108, 32) !== 0n || uint(140, 4) !== 2000n || uint(144, 4) < 2000n ||
      !word(152, expected.burnToken) || !word(184, expected.safe) ||
      uint(216, 32) !== expected.amount || !word(248, expected.safe) ||
      uint(280, 32) !== 0n || uint(312, 32) !== 0n || uint(344, 32) !== 0n) return null;
  const nonce = `0x${field(12, 32)}` as Hex;
  return nonce === ZERO_BYTES32 ? null : nonce;
}

/** Refuse fee-bearing or unavailable routes before granting allowance or burning. */
export async function standardCctpIsFree(source: number, destination: number): Promise<boolean> {
  const response = await fetch(`https://iris-api.circle.com/v2/burn/USDC/fees/${source}/${destination}`,
    { signal: AbortSignal.timeout(10_000) });
  if (!response.ok) return false;
  const fees: unknown = await response.json();
  return Array.isArray(fees) && fees.some(f => f?.finalityThreshold === 2000 &&
    (f.minimumFee === 0 || f.minimumFee === "0"));
}
