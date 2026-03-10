// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {
    PR_IGraduationRangeManager
} from "@pr/interfaces/PR_IGraduationRangeManager.sol";

/**
 * @title PR_GraduationRangeManagerMock
 * @dev Minimal mock for PR_IGraduationRangeManager for unit testing VM_Hook_CLMM.
 *      checkAndHandleGraduation returns configurable result (default: graduated false).
 */
contract PR_GraduationRangeManagerMock {
    bool public graduationResultGraduated;
    uint128 public graduationResultRemainingReserves;
    uint public graduationResultRemainingTokens;
    PR_IGraduationRangeManager.GraduationConfig public graduationConfig =
        PR_IGraduationRangeManager.GraduationConfig({
            targetTokenSells: 8e26,
            targetPrice: 0
        });

    function setGraduationResult(
        bool graduated_,
        uint128 remainingReserves_,
        uint remainingTokens_
    ) external {
        graduationResultGraduated = graduated_;
        graduationResultRemainingReserves = remainingReserves_;
        graduationResultRemainingTokens = remainingTokens_;
    }

    function checkAndHandleGraduation(
        PR_IGraduationRangeManager.GraduationContext memory
    )
        external
        returns (PR_IGraduationRangeManager.GraduationCheckResult memory)
    {
        return PR_IGraduationRangeManager.GraduationCheckResult({
            graduated: graduationResultGraduated,
            remainingReserves: graduationResultRemainingReserves,
            remainingTokens: graduationResultRemainingTokens
        });
    }
}
