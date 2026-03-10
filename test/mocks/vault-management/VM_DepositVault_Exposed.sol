// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Dependencies
import {VM_DepositVault} from "@vm/VM_DepositVault.sol";
// External Dependencies
import {IERC20} from "@oz/token/ERC20/extensions/IERC20Metadata.sol";

/**
 * @title VM_DepositVault_Exposed
 * @notice Exposes internal functions of VM_DepositVault for testing purposes
 */
contract VM_DepositVault_Exposed is VM_DepositVault {
    function exposed_processProtocolFeeViaTransfer(
        address _treasury,
        IERC20 _token,
        uint _feeAmount
    ) external {
        _processProtocolFeeViaTransfer(_treasury, _token, _feeAmount);
    }

    function exposed_validateRecipient(address receiver_) external view {
        return _validateRecipient(receiver_);
    }
}
