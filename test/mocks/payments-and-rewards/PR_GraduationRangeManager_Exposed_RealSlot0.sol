// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {PR_GraduationRangeManager} from "@pr/PR_GraduationRangeManager.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {PoolId} from "v4-core/types/PoolId.sol";

/**
 * @title PR_GraduationRangeManager_Exposed_RealSlot0
 * @dev Exposes _getPoolSlot0 without overriding it, so the production path
 *      (StateLibrary.getSlot0 / extsload) runs. Used to test item 1.3 in unit tests
 *      with a mock PoolManager that implements extsload.
 */
contract PR_GraduationRangeManager_Exposed_RealSlot0 is
    PR_GraduationRangeManager
{
    function exposed_getPoolSlot0(IPoolManager poolManager_, PoolId poolId_)
        external
        view
        returns (
            uint160 sqrtPriceX96_,
            int24 tick_,
            uint24 protocolFee_,
            uint24 lpFee_
        )
    {
        return _getPoolSlot0(poolManager_, poolId_);
    }
}
