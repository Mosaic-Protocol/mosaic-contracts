// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

// Internal
import {
    ModuleTest,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@unitTest/core-protocol/CP_ModuleTest.sol";
import {CP_Module, CP_IModule} from "@cp/CP_Module.sol";
import {
    VM_IVaultManager,
    VM_VaultManagerMock
} from "@mocks/vault-management/VM_VaultManagerMock.sol";
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";
import {OZErrors} from "@testUtilities/OZErrors.sol";

// External
import {IERC165} from "@oz/utils/introspection/IERC165.sol";
import {Clones} from "@oz/proxy/Clones.sol";
import "@oz/utils/Strings.sol";

// SuT
import {VM_TokenVault, VM_ITokenVault} from "@vm/VM_TokenVault.sol";
import {
    VM_TokenVault_Exposed
} from "@mocks/vault-management/VM_TokenVault_Exposed.sol";

contract VM_TokenVault_Test is ModuleTest {
    // SuT
    VM_TokenVault_Exposed vault;

    function setUp() public virtual {
        // Add Module to Mock CP_WorkflowCoordinator
        address impl = address(new VM_TokenVault_Exposed());
        vault = VM_TokenVault_Exposed(Clones.clone(impl));

        _setUpOrchestrator(vault);

        vault.init(_orchestrator, _METADATA, bytes(""));
    }

    function testSupportsInterface() public {
        assertTrue(vault.supportsInterface(type(VM_ITokenVault).interfaceId));
    }

    // This function also tests all the getters
    function testInit() public override(ModuleTest) {}

    function testReinitFails() public override(ModuleTest) {
        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        vault.init(_orchestrator, _METADATA, bytes(""));
    }

    //--------------------------------------------------------------------------
    // Modifiers

    /* Test withdraw() function modifiers in place
        ├── Given the caller is not the Orchestrator Admin
        │   └── And the modifier onlyOrchestratorAdmin is in position
        │       └── When the function withdraw() is called
        │           └── Then it should revert
        ├── Given the token address is invalid
        │   └── And the modifier validAddress(tok_) is in position
        │       └── When the function withdraw() is called
        │           └── Then it should revert
        ├── Given an invalid amount
        │   └── And the modifier validAmount(amt_) is in position
        │       └── When the function withdraw() is called
        │           └── Then it should revert
        └── Given the destination address is invalid
            └── And the modifier validAddress(dst_) is in position
                └── When the function withdraw() is called
                    └── Then it should revert
    */

    function testWithdraw_onlyOrchestratorAdminModifierInPosition() public {
        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IModule.Module__CallerNotAuthorized.selector,
                _authorizer.getAdminRole(),
                address(0)
            )
        );
        vm.prank(address(0));
        vault.withdraw(address(0), 0, address(0));
    }

    function testWithdraw_validAddressTokModifierInPosition() public {
        vm.expectRevert(CP_IModule.Module__InvalidAddress.selector);
        vault.withdraw(address(0), 1, address(1));
    }

    function testWithdraw_validAmountModifierInPosition() public {
        vm.expectRevert(
            VM_ITokenVault.Module__VM_TokenVault__InvalidAmount.selector
        );
        vault.withdraw(address(_token), 0, address(1));
    }

    function testWithdraw_validAddressDstModifierInPosition() public {
        vm.expectRevert(CP_IModule.Module__InvalidAddress.selector);
        vault.withdraw(address(1), 1, address(0));
    }

    //--------------------------------------------------------------------------
    // Mutating Functions

    /* Test withdraw() function
       └── Given token address is valid
           └── And the amount is valid
               └── And the destination address is valid
                   └── When the function withdraw() is called
                       └── Then it should transfer the tokens
                           └── And it should emit an event
    */

    function testWithdraw_worksGivenValidInputs(uint amount, address dst)
        public
    {
        vm.assume(amount > 0);
        vm.assume(dst != address(0) && dst != address(vault));

        // Setup
        _token.mint(address(vault), amount);

        // Test condition
        vm.expectEmit(true, true, true, true);
        emit VM_ITokenVault.TokensWithdrawn(address(_token), dst, amount);
        vault.withdraw(address(_token), amount, dst);

        assertEq(_token.balanceOf(address(vault)), 0);
        assertEq(_token.balanceOf(dst), amount);
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    /*  Test internal _ensureAmountIsValid() function
        # Given the amount is 0
        ## When the internal function _ensureAmountIsValid() is called
        ### Then it should revert
        # Given the amount is not 0
        ## When the internal function _ensureAmountIsValid() is called
        ### Then it should work
    */

    function testInternalOnlyValidAmount_revertGivenZeroAmount() public {
        vm.expectRevert(
            VM_ITokenVault.Module__VM_TokenVault__InvalidAmount.selector
        );
        vault.exposed_amountIsValid(0);
    }

    function testInternalOnlyValidAmount_worksGivenNonZeroAmount(uint amount_)
        public
        view
    {
        vm.assume(amount_ != 0);
        vault.exposed_amountIsValid(amount_);
    }
}
