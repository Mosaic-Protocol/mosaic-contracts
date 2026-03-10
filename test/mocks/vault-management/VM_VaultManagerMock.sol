// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// Internal Dependencies
import {
    CP_Module,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@cp/CP_Module.sol";
import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";

// External Libraries
import {SafeERC20} from "@oz/token/ERC20/utils/SafeERC20.sol";

contract VM_VaultManagerMock is VM_IVaultManager, CP_Module {
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        bytes4 interfaceId_IFundingManager = type(VM_IVaultManager).interfaceId;
        return interfaceId == interfaceId_IFundingManager
            || super.supportsInterface(interfaceId);
    }

    // using SafeERC20 for IERC20;

    IERC20 private _token;

    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory
    ) public override(CP_Module) initializer {
        __Module_init(orchestrator_, metadata);
    }

    function setToken(IERC20 newToken) public {
        _token = newToken;
    }

    function token() public view returns (IERC20) {
        return _token;
    }

    function deposit(uint amount) external {
        // _token.safeTransferFrom(_msgSender(), address(this), amount);
        _token.transferFrom(_msgSender(), address(this), amount);
    }

    function depositFor(address, uint amount) external {
        // _token.safeTransferFrom(_msgSender(), address(this), amount);
        _token.transferFrom(_msgSender(), address(this), amount);
    }

    function withdraw(uint amount) external {
        // _token.safeTransfer(_msgSender(), amount);
        _token.transfer(_msgSender(), amount);
    }

    function withdrawTo(address to, uint amount) external {
        // _token.safeTransfer(to, amount);
        _token.transfer(to, amount);
    }

    function transferOrchestratorToken(address to, uint amount) external {
        _token.transfer(to, amount);
    }

    function confirmAsLaunchpadFactory() external {
        // Mock implementation - just return success
    }

    function setVault(address) external {
        // Mock implementation - no-op for tests where funding manager is not a launchpad
    }
}
