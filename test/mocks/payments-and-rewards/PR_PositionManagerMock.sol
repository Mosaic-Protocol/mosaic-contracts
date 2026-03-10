// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";

/**
 * @title PR_PositionManagerMock
 * @dev Minimal mock for IPositionManager used by PR_SlugCoverageManager and PR_V4LiquidityOperator tests.
 *      Exposes nextTokenId(), setApprovalForAll, modifyLiquidities, and modifyLiquiditiesWithoutUnlock.
 */
contract PR_PositionManagerMock {
    uint private _nextTokenId;

    /// @dev When true, modifyLiquidities reverts with AlreadyUnlocked (for testing fallback path)
    bool public revertModifyLiquiditiesWithAlreadyUnlocked;

    /// @dev When true, modifyLiquiditiesWithoutUnlock reverts (for testing fallback to modifyLiquidities)
    bool public revertModifyLiquiditiesWithoutUnlock;

    /// @dev When true, modifyLiquidities reverts with ManagerLocked (for testing _revertWithReason path)
    bool public revertModifyLiquiditiesWithManagerLocked;

    /// @dev When set, modifyLiquidities reverts with this custom reason (e.g. 3 bytes for _isAlreadyUnlockedReason length < 4)
    bytes public revertModifyLiquiditiesWithCustomReason;

    /// @dev When true, modifyLiquidities reverts with no payload (0 bytes) to test _revertWithReason(empty) path
    bool public revertModifyLiquiditiesWithEmptyReason;

    function nextTokenId() external view returns (uint) {
        return _nextTokenId;
    }

    function setNextTokenId(uint id_) external {
        _nextTokenId = id_;
    }

    function setRevertModifyLiquiditiesWithAlreadyUnlocked(bool value_)
        external
    {
        revertModifyLiquiditiesWithAlreadyUnlocked = value_;
    }

    function setRevertModifyLiquiditiesWithoutUnlock(bool value_) external {
        revertModifyLiquiditiesWithoutUnlock = value_;
    }

    function setRevertModifyLiquiditiesWithManagerLocked(bool value_) external {
        revertModifyLiquiditiesWithManagerLocked = value_;
    }

    function setRevertModifyLiquiditiesWithCustomReason(bytes calldata reason_)
        external
    {
        revertModifyLiquiditiesWithCustomReason = reason_;
    }

    function setRevertModifyLiquiditiesWithEmptyReason(bool value_) external {
        revertModifyLiquiditiesWithEmptyReason = value_;
    }

    /// @dev IPositionManager.modifyLiquidities - no-op or reverts for tests
    function modifyLiquidities(bytes calldata, uint) external payable {
        if (revertModifyLiquiditiesWithEmptyReason) {
            assembly {
                revert(0, 0)
            }
        }
        if (revertModifyLiquiditiesWithCustomReason.length > 0) {
            bytes memory r = revertModifyLiquiditiesWithCustomReason;
            assembly {
                revert(add(r, 32), mload(r))
            }
        }
        if (revertModifyLiquiditiesWithManagerLocked) {
            revert IPoolManager.ManagerLocked();
        }
        if (revertModifyLiquiditiesWithAlreadyUnlocked) {
            revert IPoolManager.AlreadyUnlocked();
        }
    }

    /// @dev IPositionManager.modifyLiquiditiesWithoutUnlock - no-op or reverts for tests
    function modifyLiquiditiesWithoutUnlock(bytes calldata, bytes[] calldata)
        external
        payable
    {
        if (revertModifyLiquiditiesWithoutUnlock) {
            revert("ModifyLiquiditiesWithoutUnlock failed");
        }
    }

    /// @dev IERC721.setApprovalForAll - no-op for tests
    function setApprovalForAll(address, bool) external {}
}
