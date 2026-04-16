// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
import {VM_IDepositVault} from "@vm/interfaces/VM_IDepositVault.sol";

// Internal Dependencies
import {CP_Module, CP_IModule} from "@cp/CP_Module.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/extensions/IERC20Metadata.sol";

// External Dependencies
import {
    ERC165Upgradeable
} from "@oz-up/utils/introspection/ERC165Upgradeable.sol";

// External Libraries
import {SafeERC20} from "@oz/token/ERC20/utils/SafeERC20.sol";

/**
 * @title   Mosaic Deposit Vault Funding Manager
 *
 * @notice  This contract allows users to deposit tokens to fund the workflow.
 *
 * @dev     Implements {VM_IVaultManager} interface.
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
contract VM_DepositVault is VM_IVaultManager, VM_IDepositVault, CP_Module {
    /// @inheritdoc ERC165Upgradeable
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        return interfaceId == type(VM_IVaultManager).interfaceId
            || interfaceId == type(VM_IDepositVault).interfaceId
            || super.supportsInterface(interfaceId);
    }

    using SafeERC20 for IERC20;

    //--------------------------------------------------------------------------
    // Storage

    /// @dev	Base Points used for percentage calculation.
    ///         This value represents 100%.
    uint internal constant BPS = 10_000;

    /// @dev    The token that is deposited.
    IERC20 private _token;

    /// @dev    Storage gap for future upgrades.
    uint[50] private __gap;

    //--------------------------------------------------------------------------
    // Init Function

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData
    ) external override initializer {
        __Module_init(orchestrator_, metadata);

        // Decode the token address from configData instead of receiving it directly
        // This approach is used to maintain a consistent interface across all modules
        // while allowing different modules to have different configuration parameters
        // The trade-off is type-safety vs. interface consistency and flexibility
        address orchestratorTokenAddress = abi.decode(configData, (address));
        _token = IERC20(orchestratorTokenAddress);
    }

    //--------------------------------------------------------------------------
    // Public View Functions

    /// @inheritdoc VM_IVaultManager
    function token() public view returns (IERC20) {
        return _token;
    }

    //--------------------------------------------------------------------------
    // Public Mutating Functions

    /// @inheritdoc VM_IDepositVault
    function deposit(uint amount) external {
        address from = _msgSender();
        token().safeTransferFrom(from, address(this), amount);

        (uint collateralFeePercentage, address collateralTreasury) = _getFeeManagerCollateralFeeData(
            bytes4(keccak256(bytes("deposit(uint)")))
        );

        uint netDeposit = amount;
        // skip protocol fee collection if fee is 0
        if (collateralFeePercentage > 0) {
            uint protocolFeeAmount = amount * collateralFeePercentage / BPS;

            _processProtocolFeeViaTransfer(
                collateralTreasury, _token, protocolFeeAmount
            );
            netDeposit = amount - protocolFeeAmount;
        }
        // Emit net deposit amount (amount less protocol fee) so downstream
        // event readers have correct accounting of what actually remains in vault.
        emit Deposit(from, netDeposit);
    }

    //--------------------------------------------------------------------------
    // OnlyOrchestrator Mutating Functions

    /// @inheritdoc VM_IVaultManager
    function transferOrchestratorToken(address to, uint amount)
        external
        onlyPaymentClient
        validAddress(to)
    {
        token().safeTransfer(to, amount);

        emit TransferOrchestratorToken(to, amount);
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    /// @dev	Transfer protocol fees to the treasury.
    /// @param  treasury_ The address of the protocol treasury.
    /// @param  token_ The token to transfer the fees from.
    /// @param  feeAmount_ The amount of fees to transfer.
    function _processProtocolFeeViaTransfer(
        address treasury_,
        IERC20 token_,
        uint feeAmount_
    ) internal {
        // skip protocol fee collection if fee is 0
        if (feeAmount_ > 0) {
            _validateRecipient(treasury_);

            // transfer fee amount
            token_.safeTransfer(treasury_, feeAmount_);
            emit CP_IModule.ProtocolFeeTransferred(
                address(token_), treasury_, feeAmount_
            );
        }
    }

    /// @dev    Validates the recipient address.
    function _validateRecipient(address _receiver) internal view {
        if (_receiver == address(0) || _receiver == address(this)) {
            revert Module__DepositVault__InvalidRecipient();
        }
    }
}
