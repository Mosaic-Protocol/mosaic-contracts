// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal
import {CP_Module} from "@cp/CP_Module.sol";
import {VM_ITokenVault} from "@vm/interfaces/VM_ITokenVault.sol";

// External
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {SafeERC20} from "@oz/token/ERC20/utils/SafeERC20.sol";
import {
    ERC165Upgradeable
} from "@oz-up/utils/introspection/ERC165Upgradeable.sol";

/**
 * @title   Mosaic Token Vault
 *
 * @notice  Vault holding token reserves for later use.
 *
 * @dev     Funds can be withdrawn by the orchestrator admin.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to
 *                          our Security Policy at mosaic.build/security or
 *                          email us directly!
 *
 * @custom:version  v1.0.0
 *
 * @custom:mosaic-standard-version    v0.1.0
 *
 * @author  Mosaic
 */
contract VM_TokenVault is VM_ITokenVault, CP_Module {
    /// @inheritdoc ERC165Upgradeable
    function supportsInterface(bytes4 interfaceId_)
        public
        view
        virtual
        override(CP_Module)
        returns (bool supportsInterface_)
    {
        return interfaceId_ == type(VM_ITokenVault).interfaceId
            || super.supportsInterface(interfaceId_);
    }

    using SafeERC20 for IERC20;

    // ========================================================================
    // Modifiers

    /// @notice Modifier to guarantee the amount is valid.
    modifier amountIsValid(uint amount_) {
        _ensureAmountIsValid(amount_);
        _;
    }

    // ========================================================================
    // Public Mutating Functions

    /// @inheritdoc VM_ITokenVault
    function withdraw(address token_, uint amount_, address recipient_)
        external
        virtual
        onlyOrchestratorAdmin
        validAddress(token_)
        amountIsValid(amount_)
        validAddress(recipient_)
    {
        IERC20(token_).safeTransfer(recipient_, amount_);
        emit TokensWithdrawn(token_, recipient_, amount_);
    }

    // ========================================================================
    // Internal Functions

    /// @notice Ensure that the amount is valid.
    /// @dev    Reverts if the amount is invalid, i.e. zero.
    /// @param  amount_ The amount to validate.
    function _ensureAmountIsValid(uint amount_) internal pure {
        if (amount_ == 0) {
            revert Module__VM_TokenVault__InvalidAmount();
        }
    }
}
