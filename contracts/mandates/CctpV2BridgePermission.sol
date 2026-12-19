// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;
import {IPermission, Context} from "@sail/interfaces/IPermission.sol";
import {SailCalldata} from "./SailCalldata.sol";

// ENFORCES ON-CHAIN:
// - USDC approvals only to this Circle messenger, at most MAX_AMOUNT (never unlimited).
// - V2 depositForBurn only: USDC, positive amount <= MAX_AMOUNT, allowed destination,
//   self recipient, unrestricted destination caller, zero fee, Standard finality (2000).
// - receiveMessage only on the V2 transmitter, only exact no-hook Standard messages from
//   the bound messenger on allowed source domains, to this domain/messenger/account,
//   with amount <= MAX_AMOUNT, zero fees/expiry and the account as original depositor.
// - No native value. Circle's transmitter still verifies the attestation and nonce.
// AGENT-ENFORCED / NOT BOUNDED HERE:
// - Timing, cumulative volume and number of renewals of the bounded allowance.
// - Circle's contracts are upgradeable; this bespoke permission is not independently audited.
contract CctpV2BridgePermission is IPermission {
    bytes4 public constant BURN = bytes4(keccak256("depositForBurn(uint256,uint32,bytes32,address,bytes32,uint256,uint32)"));
    bytes4 public constant RECEIVE = bytes4(keccak256("receiveMessage(bytes,bytes)"));
    bytes4 public constant APPROVE = bytes4(keccak256("approve(address,uint256)"));
    address public immutable MESSENGER;
    address public immutable TRANSMITTER;
    address public immutable USDC;
    uint32 public immutable LOCAL_DOMAIN;
    uint256 public immutable MAX_AMOUNT;
    mapping(uint32 => bool) public isAllowedDomain;

    constructor(address messenger, address transmitter, address usdc, uint32 localDomain,
        uint32[] memory allowedDomains, uint256 maxAmount) {
        require(messenger != address(0) && transmitter != address(0) && usdc != address(0), "zero address");
        require(maxAmount > 0, "cap required");
        MESSENGER = messenger; TRANSMITTER = transmitter; USDC = usdc;
        LOCAL_DOMAIN = localDomain; MAX_AMOUNT = maxAmount;
        for (uint256 i; i < allowedDomains.length; i++) {
            require(allowedDomains[i] != localDomain, "same domain");
            isAllowedDomain[allowedDomains[i]] = true;
        }
    }

    function evaluate(bytes calldata data, Context calldata ctx) external view returns (bool) {
        if (ctx.value != 0 || data.length < 4 || bytes4(data[:4]) != ctx.selector) return false;
        if (ctx.target == USDC && ctx.selector == APPROVE) {
            if (data.length != 68) return false;
            return SailCalldata.asAddress(data, 0) == MESSENGER &&
                SailCalldata.asUint256(data, 1) <= MAX_AMOUNT;
        }
        if (ctx.target == MESSENGER && ctx.selector == BURN) {
            if (data.length != 228) return false;
            uint256 amount = SailCalldata.asUint256(data, 0);
            uint256 domain = SailCalldata.asUint256(data, 1);
            return amount > 0 && amount <= MAX_AMOUNT && domain <= type(uint32).max &&
                isAllowedDomain[uint32(domain)] &&
                SailCalldata.asBytes32(data, 2) == bytes32(uint256(uint160(ctx.account))) &&
                SailCalldata.asAddress(data, 3) == USDC &&
                SailCalldata.asBytes32(data, 4) == bytes32(0) &&
                SailCalldata.asUint256(data, 5) == 0 &&
                SailCalldata.asUint256(data, 6) == 2000;
        }
        if (ctx.target == TRANSMITTER && ctx.selector == RECEIVE) {
            // Malformed ABI may revert; the kernel treats this as a denial.
            (bytes memory message, bytes memory attestation) = abi.decode(data[4:], (bytes, bytes));
            if (message.length != 376 || attestation.length == 0) return false;
            uint256 amount = uint256(_word(message, 216));
            return _u32(message, 0) == 1 && _u32(message, 148) == 1 &&
                isAllowedDomain[_u32(message, 4)] && _u32(message, 8) == LOCAL_DOMAIN &&
                _word(message, 44) == bytes32(uint256(uint160(MESSENGER))) &&
                _word(message, 76) == bytes32(uint256(uint160(MESSENGER))) &&
                _word(message, 108) == bytes32(0) &&
                _u32(message, 140) == 2000 && _u32(message, 144) >= 2000 &&
                _word(message, 184) == bytes32(uint256(uint160(ctx.account))) &&
                _word(message, 248) == bytes32(uint256(uint160(ctx.account))) &&
                amount > 0 && amount <= MAX_AMOUNT &&
                _word(message, 280) == bytes32(0) && _word(message, 312) == bytes32(0) &&
                _word(message, 344) == bytes32(0);
        }
        return false;
    }
    function _word(bytes memory data, uint256 offset) private pure returns (bytes32 result) {
        assembly { result := mload(add(add(data, 32), offset)) }
    }
    function _u32(bytes memory data, uint256 offset) private pure returns (uint32) {
        return uint32(uint256(_word(data, offset)) >> 224);
    }
    function discriminator() external pure returns (bytes32) { return keccak256("CctpV2BridgePermission"); }
}
