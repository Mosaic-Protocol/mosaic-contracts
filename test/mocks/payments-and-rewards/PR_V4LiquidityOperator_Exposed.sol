// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {PR_V4LiquidityOperator} from "@pr/PR_V4LiquidityOperator.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";

/**
 * @title PR_V4LiquidityOperator_Exposed
 * @dev Exposes internal functions of PR_V4LiquidityOperator for unit testing.
 */
contract PR_V4LiquidityOperator_Exposed is PR_V4LiquidityOperator {
    function exposed_isManagerLockedReason(bytes memory reason_)
        external
        pure
        returns (bool isLocked_)
    {
        return _isManagerLockedReason(reason_);
    }

    function exposed_isInsufficientBalanceError(bytes memory reason_)
        external
        pure
        returns (bool isInsufficientBalance_)
    {
        return _isInsufficientBalanceError(reason_);
    }
}
