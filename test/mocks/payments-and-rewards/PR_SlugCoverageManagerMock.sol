// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {
    PR_ISlugCoverageManager
} from "@pr/interfaces/PR_ISlugCoverageManager.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";

/**
 * @title PR_SlugCoverageManagerMock
 * @dev Minimal mock for PR_ISlugCoverageManager for unit testing PR_GraduationRangeManager and VM_Hook_CLMM.
 *      Implements finishSlugs, initialSeed, rebalancingConfig, maintainProactiveCoverage.
 */
contract PR_SlugCoverageManagerMock {
    int24 public lastFinishSlugsTick;

    function finishSlugs(int24 currentTick_) external {
        lastFinishSlugsTick = currentTick_;
    }

    function initialSeed(PR_ISlugCoverageManager.InitialSeedContext calldata)
        external {}

    function rebalancingConfig()
        external
        pure
        returns (PR_ISlugCoverageManager.RebalancingConfig memory)
    {
        return PR_ISlugCoverageManager.RebalancingConfig({
            slugRangeWidth: 120,
            slugsAhead: 5,
            maxSupply: 1e27
        });
    }

    function maintainProactiveCoverage(
        PR_ISlugCoverageManager.ProactiveCoverageContext calldata,
        bool
    ) external {}
}
