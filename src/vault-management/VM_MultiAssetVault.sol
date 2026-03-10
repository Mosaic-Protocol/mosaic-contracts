// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";

// Internal Interfaces
import {VM_IMultiAssetVault} from "@vm/interfaces/VM_IMultiAssetVault.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

import {PR_IRewarder} from "@pr/interfaces/PR_IRewarder.sol";

// External Dependencies
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {SafeERC20} from "@oz/token/ERC20/utils/SafeERC20.sol";
import {Address} from "@oz/utils/Address.sol";
import {ERC6909} from "solmate/tokens/ERC6909.sol";

/**
 * @title   Mosaic Multi Asset Vault Logic Module
 *
 * @notice  A vault that supports multiple assets and provides functionality for ERC6909.
 *          This contract allows deposits and withdrawals of various assets, including native ETH.
 *
 * @dev     Implements {VM_IMultiAssetVault} and {PR_IRewarder} interfaces.
 *          Native ETH is represented by address(0).
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer
 *                          to our Security Policy at mosaic.build/security
 *                          or email us directly!
 *
 * @custom:version 1.1.0
 *
 * @author  Mosaic
 */
contract VM_MultiAssetVault is CP_Module, ERC6909, VM_IMultiAssetVault {
    using SafeERC20 for IERC20;
    using Address for address payable;

    //--------------------------------------------------------------------------
    // Storage

    /// @notice Mapping of token indices to token addresses for contract-owned tokens
    mapping(uint index => address token) internal _contractOwnedTokens;

    /// @notice Index for tracking the number of contract-owned tokens.
    uint public contractOwnedTokensIndex;

    /// @notice Address authorized to execute arbitrary strategies.
    address internal _strategyExecutor;

    //--------------------------------------------------------------------------
    // Modifiers

    /// @notice Ensures only the authorized strategy executor can execute the function.
    modifier onlyStrategyExecutor() {
        _requireStrategyExecutor();
        _;
    }

    //--------------------------------------------------------------------------
    // Initializer

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData_
    ) external virtual override(CP_Module) initializer {
        __VM_MultiAssetVault_Init(
            orchestrator_, metadata, abi.decode(configData_, (address))
        );
    }

    function __VM_MultiAssetVault_Init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        address strategyExecutor_
    ) internal onlyInitializing {
        __Module_init(orchestrator_, metadata);
        _strategyExecutor = strategyExecutor_; // this can be address(0) and be set later on _supplyDependencies
    }

    //--------------------------------------------------------------------------
    // Introspection

    /// @inheritdoc CP_Module
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(ERC6909, CP_Module)
        returns (bool supportsInterface_)
    {
        return interfaceId == type(VM_IMultiAssetVault).interfaceId
            || interfaceId == type(PR_IRewarder).interfaceId
            || CP_Module.supportsInterface(interfaceId)
            || ERC6909.supportsInterface(interfaceId);
    }

    //--------------------------------------------------------------------------
    // Public Functions - Getter Functions

    //--------------------------------------------------------------------------
    // Configuration Getters

    /// @notice Returns the address of the strategy executor.
    /// @return strategyExecutor_ The address of the strategy executor.
    function strategyExecutor()
        external
        view
        override
        returns (address strategyExecutor_)
    {
        strategyExecutor_ = _strategyExecutor;
    }

    /// @notice Returns the contract-owned token at the specified index.
    /// @param   index_ The index of the token.
    /// @return  token_ The address of the token at the specified index.
    function contractOwnedTokens(uint index_)
        external
        view
        returns (address token_)
    {
        token_ = _contractOwnedTokens[index_];
    }

    //--------------------------------------------------------------------------
    // Public Functions - Mutating Functions

    /// @notice Executes arbitrary strategies by calling multiple contracts.
    /// @dev    Only callable by the authorized strategy executor. Executes calls in sequence.
    /// @param   contracts_ Array of contract addresses to call.
    /// @param   data_ Array of call data for each contract.
    /// @param   msgValues_ Array of ETH values to send with each call.
    function executeStrategy(
        address[] calldata contracts_,
        bytes[] calldata data_,
        uint[] calldata msgValues_
    ) external onlyStrategyExecutor {
        if (
            contracts_.length != data_.length
                || data_.length != msgValues_.length
        ) {
            revert VM_IMultiAssetVault.Module__VM_MultiAssetVault__ArrayLengthsMismatch();
        }

        for (uint i = 0; i < contracts_.length; i++) {
            (bool success,) = contracts_[i].call{value: msgValues_[i]}(data_[i]);
            if (!success) {
                revert VM_IMultiAssetVault.Module__VM_MultiAssetVault__CallFailed();
            }
        }
    }

    /// @notice Deposits a specified amount of an asset into the vault.
    /// @dev    If depositing ETH, the value sent with the transaction must match the specified amount.
    ///         Emits a {Module__VM_MultiAssetVault__Deposit} event.
    /// @param   asset_ The ERC20 token being deposited (use address(0) for ETH).
    /// @param   amount_ The amount of the asset to deposit.
    /// @param   receiver_ The address to receive the minted shares.
    function deposit(IERC20 asset_, uint amount_, address receiver_)
        public
        payable
    {
        // check if eth
        if (address(asset_) == address(0)) {
            if (msg.value != amount_) {
                revert VM_IMultiAssetVault.Module__VM_MultiAssetVault__IncorrectAmount();
            }
        }

        if (address(asset_) != address(0)) {
            asset_.safeTransferFrom(msg.sender, address(this), amount_);
        }

        _mint(receiver_, uint(uint160(address(asset_))), amount_);

        if (receiver_ == address(this)) {
            _contractOwnedTokens[contractOwnedTokensIndex] = address(asset_);
            contractOwnedTokensIndex++;
        }

        emit VM_IMultiAssetVault.Module__VM_MultiAssetVault__Deposit(
            msg.sender, receiver_, asset_, amount_
        );
    }

    /// @notice Withdraws a specified amount of an asset from the vault.
    /// @dev    Only callable by the owner of the asset.
    /// @param   asset_ The ERC20 token being withdrawn (use address(0) for ETH).
    /// @param   amount_ The amount of the asset to withdraw.
    /// @param   receiver_ The address to receive the withdrawn assets.
    /// @param   owner_ The address of the owner of the asset.
    function withdraw(
        IERC20 asset_,
        uint amount_,
        address receiver_,
        address owner_
    ) public {
        uint assetId = uint(uint160(address(asset_)));

        _approveOrTransferFrom(owner_, address(asset_), amount_);

        _burn(owner_, assetId, amount_);

        if (address(asset_) == address(0)) {
            payable(receiver_).sendValue(amount_);
        } else {
            asset_.safeTransfer(receiver_, amount_);
        }
    }

    //--------------------------------------------------------------------------
    // Public View Functions

    /// @notice Returns the total amount of the specified asset held in the vault.
    /// @dev    For ETH, this returns the contract's balance; for ERC20 tokens, it returns the token balance.
    /// @param   asset_ The ERC20 token to query (use address(0) for ETH).
    /// @return  totalAssets_ The total amount of the specified asset held in the vault.
    function totalAssets(IERC20 asset_)
        public
        view
        returns (uint totalAssets_)
    {
        if (address(asset_) == address(0)) {
            totalAssets_ = address(this).balance;
        } else {
            totalAssets_ = asset_.balanceOf(address(this));
        }
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    //--------------------------------------------------------------------------
    // Token Access

    /// @notice Gets a contract-owned token by index.
    /// @param   index_ The index of the token.
    /// @return  token_ The address of the token.
    function _getContractOwnedToken(uint index_)
        internal
        view
        returns (address token_)
    {
        token_ = _contractOwnedTokens[index_];
    }

    //--------------------------------------------------------------------------
    // Transfer Logic

    /// @notice Approves or transfers from the owner to the contract.
    /// @param   owner_ The address of the owner.
    /// @param   asset_ The address of the asset.
    /// @param   shares_ The amount of shares to approve or transfer.
    function _approveOrTransferFrom(
        address owner_,
        address asset_,
        uint shares_
    ) internal {
        if (_msgSender() != owner_) {
            uint allowed =
                allowance[owner_][_msgSender()][uint(uint160(asset_))];
            if (allowed != type(uint).max) {
                allowance[owner_][_msgSender()][uint(uint160(asset_))] =
                    allowed - shares_;
            }
        }
    }

    function _requireStrategyExecutor() internal view {
        if (msg.sender != _strategyExecutor) {
            revert VM_IMultiAssetVault.Module__VM_MultiAssetVault__InvalidStrategyExecutor();
        }
    }

    //--------------------------------------------------------------------------
    // Fallback Functions

    /// @notice Fallback function to handle ETH deposits.
    /// @dev    This function allows the contract to accept ETH deposits.
    receive() external payable {}
}
