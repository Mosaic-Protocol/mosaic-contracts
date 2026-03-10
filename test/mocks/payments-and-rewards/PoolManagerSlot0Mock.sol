// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {PoolId} from "v4-core/types/PoolId.sol";
import {StateLibrary} from "v4-core/libraries/StateLibrary.sol";

/**
 * @title PoolManagerSlot0Mock
 * @dev Mock that implements extsload(bytes32) and returns a configurable slot0
 *      for a given pool. Used to test PR_GraduationRangeManager._getPoolSlot0
 *      (and thus StateLibrary.getSlot0) in unit tests without a real PoolManager.
 */
contract PoolManagerSlot0Mock {
    mapping(bytes32 => bytes32) private _storage;

    /// @dev Encode slot0 in the same layout as StateLibrary.getSlot0 decodes:
    ///      bottom 160 bits = sqrtPriceX96, next 24 = tick, next 24 = protocolFee, last 24 = lpFee.
    function _encodeSlot0(
        uint160 sqrtPriceX96_,
        int24 tick_,
        uint24 protocolFee_,
        uint24 lpFee_
    ) internal pure returns (bytes32) {
        return bytes32(uint(sqrtPriceX96_))
            | bytes32(uint(uint24(int24(tick_))) << 160)
            | bytes32(uint(protocolFee_) << 184) | bytes32(uint(lpFee_) << 208);
    }

    /// @dev Set slot0 for a pool using the same slot key as StateLibrary.
    function setSlot0ForPool(
        PoolId poolId_,
        uint160 sqrtPriceX96_,
        int24 tick_,
        uint24 protocolFee_,
        uint24 lpFee_
    ) external {
        bytes32 stateSlot = keccak256(
            abi.encodePacked(PoolId.unwrap(poolId_), StateLibrary.POOLS_SLOT)
        );
        _storage[stateSlot] =
            _encodeSlot0(sqrtPriceX96_, tick_, protocolFee_, lpFee_);
    }

    /// @dev IExtsload-compatible: return stored value for slot (used by StateLibrary.getSlot0).
    function extsload(bytes32 slot) external view returns (bytes32) {
        return _storage[slot];
    }
}
