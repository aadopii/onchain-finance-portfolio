// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;
import {Context} from "@sail/interfaces/IPermission.sol";
import {CctpV2BridgePermission} from "../mandates/CctpV2BridgePermission.sol";
contract CctpV2BridgePermissionTest {
    address constant MSG = address(0x1111);
    address constant TXMIT = address(0x2222);
    address constant USDC = address(0x3333);
    address constant SAFE = address(0x4444);
    CctpV2BridgePermission p;
    function setUp() public {
        uint32[] memory domains = new uint32[](1); domains[0] = 0;
        p = new CctpV2BridgePermission(MSG, TXMIT, USDC, 6, domains, 1000e6);
    }
    function ctx(address target, bytes memory data) internal view returns(Context memory c) {
        c.account = SAFE; c.target = target; c.selector = bytes4(data);
    }
    function burn() internal view returns(bytes memory) {
        return abi.encodeWithSelector(p.BURN(), 500e6, uint32(0), bytes32(uint256(uint160(SAFE))),
            USDC, bytes32(0), uint256(0), uint32(2000));
    }
    function setWord(bytes memory data, uint256 offset, uint256 value) internal pure {
        assembly { mstore(add(add(data, 32), offset), value) }
    }
    function test_BurnAndCappedApprove() public view {
        bytes memory b = burn(); require(p.evaluate(b, ctx(MSG,b)));
        b = abi.encodeWithSelector(p.APPROVE(), MSG, 1000e6);
        require(p.evaluate(b, ctx(USDC,b)));
        b = abi.encodeWithSelector(p.APPROVE(), MSG, 0);
        require(p.evaluate(b, ctx(USDC,b)));
    }
    function test_RejectEveryBurnBound() public view {
        uint256[7] memory bad = [uint256(1000e6+1),1,uint256(uint160(address(0xBAD))),
            uint256(uint160(address(0xBAD))),1,1,1000];
        for(uint256 i; i<7; i++) {
            bytes memory b=burn(); setWord(b,4+i*32,bad[i]);
            require(!p.evaluate(b,ctx(MSG,b)),"burn bound");
        }
        bytes memory b=burn();setWord(b,4,0);require(!p.evaluate(b,ctx(MSG,b)),"zero burn");
        b=burn();setWord(b,36,1<<32);require(!p.evaluate(b,ctx(MSG,b)),"noncanonical domain");
        b=burn();require(!p.evaluate(b,ctx(TXMIT,b)),"wrong target");
        Context memory c=ctx(MSG,b);c.value=1;require(!p.evaluate(b,c),"native value");
        c=ctx(MSG,b);c.selector=p.APPROVE();require(!p.evaluate(b,c),"selector mismatch");
        b=abi.encodeWithSignature("depositForBurn(uint256,uint32,bytes32,address)",500e6,0,bytes32(uint256(uint160(SAFE))),USDC);
        require(!p.evaluate(b,ctx(MSG,b)),"legacy selector");
    }
    function test_RejectApprovalAbuse() public view {
        bytes memory b=abi.encodeWithSelector(p.APPROVE(),MSG,type(uint256).max);
        require(!p.evaluate(b,ctx(USDC,b)),"infinite");
        b=abi.encodeWithSelector(p.APPROVE(),TXMIT,100e6);require(!p.evaluate(b,ctx(USDC,b)),"spender");
        b=abi.encodeWithSelector(p.APPROVE(),MSG,100e6);require(!p.evaluate(b,ctx(MSG,b)),"token");
        Context memory c=ctx(USDC,b);c.value=1;require(!p.evaluate(b,c),"value");
        b=abi.encodePacked(p.APPROVE());require(!p.evaluate(b,ctx(USDC,b)),"short");
    }
    function message() internal pure returns(bytes memory) {
        bytes memory header=abi.encodePacked(uint32(1),uint32(0),uint32(6),bytes32(uint256(1)),
            bytes32(uint256(uint160(MSG))),bytes32(uint256(uint160(MSG))),bytes32(0),
            uint32(2000),uint32(2000));
        bytes memory body=abi.encodePacked(uint32(1),bytes32(uint256(uint160(USDC))),
            bytes32(uint256(uint160(SAFE))),uint256(500e6),bytes32(uint256(uint160(SAFE))),
            uint256(0),uint256(0),uint256(0));
        return bytes.concat(header,body);
    }
    function receiveData(bytes memory m) internal view returns(bytes memory) {
        return abi.encodeWithSelector(p.RECEIVE(),m,hex"abcd");
    }
    function test_ReceiveAndRejectWrongFields() public view {
        bytes memory b=receiveData(message());require(p.evaluate(b,ctx(TXMIT,b)),"valid mint");
        uint256[14] memory offsets=[uint256(0),4,8,44,76,108,140,144,148,184,216,248,280,312];
        for(uint256 i;i<offsets.length;i++) {
            bytes memory m=message();
            if(offsets[i]==144) setWord(m,144,0);
            else setWord(m,offsets[i],type(uint256).max);
            b=receiveData(m);require(!p.evaluate(b,ctx(TXMIT,b)),"mint bound");
        }
        bytes memory m=message();setWord(m,344,1);b=receiveData(m);require(!p.evaluate(b,ctx(TXMIT,b)),"expiry");
        b=receiveData(abi.encodePacked(message(),hex"ab"));require(!p.evaluate(b,ctx(TXMIT,b)),"hook");
        b=receiveData(message());require(!p.evaluate(b,ctx(MSG,b)),"wrong mint target");
        Context memory c=ctx(TXMIT,b);c.value=1;require(!p.evaluate(b,c),"mint value");
    }
    function testFuzz_RejectAmountsAboveCap(uint256 amount) public view {
        if(amount<=1000e6)return;
        bytes memory b=burn();setWord(b,4,amount);require(!p.evaluate(b,ctx(MSG,b)));
    }
}
