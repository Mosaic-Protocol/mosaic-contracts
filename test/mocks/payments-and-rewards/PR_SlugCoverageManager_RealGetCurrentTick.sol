// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {PR_SlugCoverageManager} from "@pr/PR_SlugCoverageManager.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";

/**
 * @title PR_SlugCoverageManager_RealGetCurrentTick
 * @dev Extends PR_SlugCoverageManager without overriding _getCurrentTick, so the real
 *      implementation (StateLibrary.getSlot0, early returns) is used. Exposes
 *      _getCurrentTick for unit testing the real body.
 */
contract PR_SlugCoverageManager_RealGetCurrentTick is PR_SlugCoverageManager {
    function exposed_getCurrentTick(
        PoolKey memory poolKey_,
        IPoolManager poolManager_
    ) external view returns (int24 currentTick_) {
        return _getCurrentTick(poolKey_, poolManager_);
    }
}
