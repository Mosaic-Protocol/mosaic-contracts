// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {PoolKey} from "v4-core/types/PoolKey.sol";
import {
    IPositionManager
} from "v4-periphery/src/interfaces/IPositionManager.sol";

/**
 * @title PR_V4LiquidityOperatorMock
 * @dev Mock for PR_IV4LiquidityOperator for unit testing PR_SlugCoverageManager.
 *      Implements only the functions called by PR_SlugCoverageManager.
 */
contract PR_V4LiquidityOperatorMock {
    IPositionManager private _positionManager;
    uint private _nextTokenId;

    constructor(IPositionManager positionManager_) {
        _positionManager = positionManager_;
    }

    function setPositionManager(IPositionManager positionManager_) external {
        _positionManager = positionManager_;
    }

    function setNextTokenId(uint id_) external {
        _nextTokenId = id_;
    }

    function positionManager()
        external
        view
        returns (IPositionManager positionManager_)
    {
        return _positionManager;
    }

    function mintPosition(
        PoolKey memory,
        int24,
        int24,
        uint128,
        uint128,
        uint128,
        address,
        bool
    ) external returns (uint tokenId_) {
        tokenId_ = _nextTokenId;
        _nextTokenId++;
        return tokenId_;
    }

    function executePositionManagerActions(bytes memory, bytes[] memory, bool)
        external
        returns (bool success_)
    {
        return true;
    }

    function renewApprovals(PoolKey memory) external {}
}
