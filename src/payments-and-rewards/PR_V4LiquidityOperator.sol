// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    PR_IV4LiquidityOperator
} from "@pr/interfaces/PR_IV4LiquidityOperator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";

// External Interfaces
import {
    IPositionManager
} from "v4-periphery/src/interfaces/IPositionManager.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {IERC20} from "@oz/token/ERC20/extensions/IERC20Metadata.sol";
import {
    IAllowanceTransfer
} from "permit2/src/interfaces/IAllowanceTransfer.sol";

// External Dependencies
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {Currency} from "v4-core/types/Currency.sol";

// External Libraries
import {PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {Actions} from "v4-periphery/src/libraries/Actions.sol";
import {SafeERC20} from "@oz/token/ERC20/utils/SafeERC20.sol";

/**
 * @title   Mosaic V4 Liquidity Operator
 *
 * @notice  This module manages Uniswap V4 liquidity positions (slugs).
 *
 * @dev     Handles minting, burning, and increasing liquidity for concentrated liquidity positions
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer
 *                          to our Security Policy at mosaic.build/security
 *                          or email us directly!
 *
 * @custom:version 1.0.0
 *
 * @custom:mosaic-standard-version    v0.1.0
 *
 * @author  Mosaic
 */
contract PR_V4LiquidityOperator is PR_IV4LiquidityOperator, CP_Module {
    using SafeERC20 for IERC20;
    using PoolIdLibrary for PoolKey;

    /// @inheritdoc CP_Module
    function supportsInterface(bytes4 interfaceId_)
        public
        view
        virtual
        override(CP_Module)
        returns (bool supported_)
    {
        return interfaceId_ == type(PR_IV4LiquidityOperator).interfaceId
            || super.supportsInterface(interfaceId_);
    }

    //--------------------------------------------------------------------------
    // Storage

    /// @notice The PositionManager contract used for position operations
    IPositionManager private _positionManager;

    /// @notice Permit2 contract address (deterministic across all chains)
    /// @dev Address: 0x000000000022D473030F116dDEE9F6B43aC78BA3
    IAllowanceTransfer private constant PERMIT2 =
        IAllowanceTransfer(address(0x000000000022D473030F116dDEE9F6B43aC78BA3));

    /// @notice Storage gap for future upgrades
    uint[50] private __gap;

    //--------------------------------------------------------------------------
    // Init Function

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        CP_IModule.Metadata memory metadata,
        bytes memory configData_
    ) external override(CP_IModule, CP_Module) initializer {
        __Module_init(orchestrator_, metadata);
        (IPositionManager positionManager_) =
            abi.decode(configData_, (IPositionManager));
        if (address(positionManager_) == address(0)) {
            revert PositionManagerNotSet();
        }
        _positionManager = positionManager_;
    }

    //--------------------------------------------------------------------------
    // Modifiers

    /// @dev	Verifies that the caller is an active module.
    /// @param  module The address of the module.
    modifier onlyModule(address module) {
        _onlyModule(module);
        _;
    }

    //--------------------------------------------------------------------------
    // Public Mutating Functions

    /// @notice Mint a liquidity position with both tokens via PositionManager
    /// @dev Encodes the MINT_POSITION action with parameters and calls modifyLiquidities.
    ///      Used for bootstrap liquidity in empty pools.
    /// @param poolKey_ The PoolKey for the Uniswap V4 pool
    /// @param tickLower_ Lower tick bound
    /// @param tickUpper_ Upper tick bound
    /// @param liquidity_ Calculated liquidity amount
    /// @param amount0Max_ Maximum amount of token0 to deposit
    /// @param amount1Max_ Maximum amount of token1 to deposit
    /// @param owner_ Address that will own the position
    /// @param useWithoutUnlock_ If true, attempts to call PosM.modifyLiquiditiesWithoutUnlock first
    /// @return tokenId_ The ERC721 token ID of the minted position
    function mintPosition(
        PoolKey memory poolKey_,
        int24 tickLower_,
        int24 tickUpper_,
        uint128 liquidity_,
        uint128 amount0Max_,
        uint128 amount1Max_,
        address owner_,
        bool useWithoutUnlock_
    ) external onlyModule(_msgSender()) returns (uint tokenId_) {
        // Get next token ID before minting (PositionManager assigns IDs sequentially)
        tokenId_ = _positionManager.nextTokenId();

        // Prepare MINT_POSITION action
        bytes memory actions_ = new bytes(3);
        bytes[] memory params_ = new bytes[](3);
        actions_[0] = bytes1(uint8(Actions.MINT_POSITION));
        params_[0] = abi.encode(
            poolKey_,
            tickLower_,
            tickUpper_,
            uint(liquidity_),
            amount0Max_,
            amount1Max_,
            owner_,
            bytes("")
        );

        // Prepare CLOSE_CURRENCY actions
        actions_[1] = bytes1(uint8(Actions.CLOSE_CURRENCY));
        params_[1] = abi.encode(poolKey_.currency0);
        actions_[2] = bytes1(uint8(Actions.CLOSE_CURRENCY));
        params_[2] = abi.encode(poolKey_.currency1);

        executePositionManagerActions(actions_, params_, useWithoutUnlock_);

        emit PositionMinted(tokenId_, tickLower_, tickUpper_, liquidity_);
        return tokenId_;
    }

    /// @notice Renew Permit2 approvals for both tokens
    /// @dev Used for special cases like graduation range that require two-sided liquidity
    ///      and may need to renew expired approvals
    /// @param poolKey_ The PoolKey for the Uniswap V4 pool
    function renewApprovals(PoolKey memory poolKey_)
        external
        override
        onlyModule(_msgSender())
    {
        IERC20 token0 = IERC20(Currency.unwrap(poolKey_.currency0));
        IERC20 token1 = IERC20(Currency.unwrap(poolKey_.currency1));

        // Step 1: Approve Permit2 on both tokens
        token0.approve(address(PERMIT2), type(uint).max);
        token1.approve(address(PERMIT2), type(uint).max);

        // Step 2: Approve PositionManager as spender in Permit2 for both tokens
        PERMIT2.approve(
            address(token0),
            address(_positionManager),
            type(uint160).max,
            type(uint48).max
        );
        PERMIT2.approve(
            address(token1),
            address(_positionManager),
            type(uint160).max,
            type(uint48).max
        );
    }

    /// @notice Execute position manager actions
    /// @dev Executes the actions and parameters using the PositionManager contract
    /// @param actions_ The actions to perform
    /// @param params_ The parameters to provide for the actions
    /// @param useWithoutUnlock_ If true, attempts to call PosM.modifyLiquiditiesWithoutUnlock first
    /// @return success_ True if the operation was successful
    function executePositionManagerActions(
        bytes memory actions_,
        bytes[] memory params_,
        bool useWithoutUnlock_
    ) public returns (bool success_) {
        if (useWithoutUnlock_) {
            try _positionManager.modifyLiquiditiesWithoutUnlock(
                    actions_, params_
                ) {
                return true;
            } catch {
                // Fall through to try modifyLiquidities path
            }
        }

        // Try standard path with unlock
        bytes memory unlockData = abi.encode(actions_, params_);
        uint deadline = block.timestamp + 60;
        try _positionManager.modifyLiquidities(unlockData, deadline) {
            return true;
        } catch (bytes memory reason) {
            // If AlreadyUnlocked, try withoutUnlock path as fallback
            if (_isAlreadyUnlockedReason(reason)) {
                // Pool is already unlocked, use withoutUnlock path
                _positionManager.modifyLiquiditiesWithoutUnlock(
                    actions_, params_
                );
                return true;
            }
            _revertWithReason(reason);
        }
    }

    //--------------------------------------------------------------------------
    // Public View Functions

    /// @inheritdoc PR_IV4LiquidityOperator
    /// @notice Get the PositionManager address
    /// @return positionManager_ The PositionManager contract address
    function positionManager()
        external
        view
        returns (IPositionManager positionManager_)
    {
        return _positionManager;
    }

    //--------------------------------------------------------------------------
    // Private Functions

    /// @notice Check if the reason is a ManagerLocked error
    /// @dev Checks if the reason is a ManagerLocked error
    /// @param reason_ The reason to check
    /// @return isLocked_ True if the reason is a ManagerLocked error
    function _isManagerLockedReason(bytes memory reason_)
        internal
        pure
        returns (bool isLocked_)
    {
        if (reason_.length < 4) {
            return false;
        }
        bytes4 selector;
        assembly {
            selector := mload(add(reason_, 32))
        }
        return selector == IPoolManager.ManagerLocked.selector;
    }

    /// @notice Check if the reason is an AlreadyUnlocked error
    /// @dev Checks if the reason is an AlreadyUnlocked error
    /// @param reason_ The reason to check
    /// @return isUnlocked_ True if the reason is an AlreadyUnlocked error
    function _isAlreadyUnlockedReason(bytes memory reason_)
        private
        pure
        returns (bool isUnlocked_)
    {
        if (reason_.length < 4) {
            return false;
        }
        bytes4 selector;
        assembly {
            selector := mload(add(reason_, 32))
        }
        return selector == IPoolManager.AlreadyUnlocked.selector;
    }

    /// @notice Check if the reason is an InsufficientBalance error
    /// @dev Checks if the reason is an InsufficientBalance error
    /// @param reason_ The reason to check
    /// @return isInsufficientBalance_ True if the reason is an InsufficientBalance error
    function _isInsufficientBalanceError(bytes memory reason_)
        internal
        pure
        returns (bool isInsufficientBalance_)
    {
        if (reason_.length < 4) {
            return false;
        }
        bytes4 selector;
        assembly {
            selector := mload(add(reason_, 32))
        }
        // ERC20InsufficientBalance(address,uint256,uint256) selector is 0xe450d38c
        // WrappedError selector is 0xf27f64e4
        return selector == 0xe450d38c || selector == 0xf27f64e4;
    }

    /// @notice Revert with the reason
    /// @dev Reverts with the reason
    /// @param reason_ The reason to revert with
    function _revertWithReason(bytes memory reason_) private pure {
        if (reason_.length == 0) {
            revert PositionMintFailed();
        }
        assembly {
            revert(add(reason_, 32), mload(reason_))
        }
    }

    /// @dev	Verifies that the caller is an active module.
    /// @param  module The address of the module.
    function _onlyModule(address module) internal view {
        if (!orchestrator().isModule(module)) {
            revert NotActiveModule(module);
        }
    }
}
