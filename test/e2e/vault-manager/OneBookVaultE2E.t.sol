// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import "forge-std/console.sol";

// Internal Dependencies
import {
    E2ETest,
    CP_ICoordinatorFactory,
    CP_IWorkflowCoordinator
} from "test/e2e/E2ETest.sol";

// SuT
import {VM_OneBookVault} from "@vm/VM_OneBookVault.sol";
import {VM_IOneBookVault} from "@vm/interfaces/VM_IOneBookVault.sol";
import {RiskEngine} from "@vm/RiskEngine.sol";

// Mocks
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";
import {
    VM_OneBookVaultAdapterMock
} from "@mocks/vault-management/VM_OneBookVaultAdapterMock.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {IERC165} from "@oz/utils/introspection/IERC165.sol";

/// @notice Proves VM_OneBookVault composes with the rest of the Mosaic protocol: deployed via the
///         real module factory/beacon pipeline, sharing the same orchestrator, role authorizer
///         (AG_Roles), payment processor (PR_SimplePaymentProcessor), and funding manager
///         (VM_DepositVault) as any other logic module — not the unit-test mock harness.
contract OneBookVaultE2E is E2ETest {
    CP_ICoordinatorFactory.ModuleConfig[] moduleConfigurations;

    ERC20Mock usdc;
    VM_OneBookVaultAdapterMock adapter;

    address alice = address(0xA11CE);
    address keeper = address(0xBEEF);

    function setUp() public override {
        super.setUp();

        usdc = new ERC20Mock("USD Coin", "USDC", 6);
        adapter = new VM_OneBookVaultAdapterMock(IERC20(address(usdc)));
        usdc.mint(address(adapter), 1_000_000_000); // venue counterparty liquidity

        // FundingManager
        setUpDepositVaultFundingManager();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_VM_DepositVault, abi.encode(address(usdc))
            )
        );

        // Authorizer
        setUpRoleAuthorizer();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_AG_Roles, abi.encode(address(this))
            )
        );

        // PaymentProcessor
        setUpSimplePaymentProcessor();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_PR_SimplePaymentProcessor, bytes("")
            )
        );

        // Additional Logic Module: VM_OneBookVault
        setUpOneBookVault();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_VM_OneBookVault,
                abi.encode(address(usdc), address(adapter))
            )
        );
    }

    function _plan() internal pure returns (RiskEngine.Leg[] memory p) {
        p = new RiskEngine.Leg[](2);
        p[0] = RiskEngine.Leg(0, RiskEngine.Side.LONG, 100, 400_000);
        p[1] = RiskEngine.Leg(1, RiskEngine.Side.LONG, 100, 250_000);
    }

    function _resolutionTimes() internal view returns (uint[] memory t) {
        t = new uint[](2);
        t[0] = block.timestamp + 12 hours;
        t[1] = block.timestamp + 3 days;
    }

    function test_e2e_OneBookVault_composesWithOtherModules() public {
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false, independentUpdateAdmin: address(0)
            });

        CP_IWorkflowCoordinator orchestrator =
            _create_E2E_Orchestrator(workflowConfig, moduleConfigurations);

        // Find the deployed VM_OneBookVault proxy among the orchestrator's registered modules.
        address[] memory modules = orchestrator.listModules();
        address vaultAddress;
        for (uint i = 0; i < modules.length; i++) {
            if (IERC165(modules[i])
                    .supportsInterface(type(VM_IOneBookVault).interfaceId)) {
                vaultAddress = modules[i];
                break;
            }
        }
        assertTrue(
            vaultAddress != address(0),
            "VM_OneBookVault not found in orchestrator module list"
        );
        VM_OneBookVault vault = VM_OneBookVault(vaultAddress);

        // Proof 1: vault is registered with the real orchestrator and answers ERC165 through it.
        assertTrue(
            IERC165(vaultAddress)
                .supportsInterface(type(VM_IOneBookVault).interfaceId)
        );

        // Proof 2: role grants flow through the REAL AG_Roles authorizer, not a mock.
        vm.prank(alice);
        vm.expectRevert();
        vault.resolve(0, true); // alice never granted RESOLVER_ROLE -> reverts

        vault.grantModuleRole(vault.RESOLVER_ROLE(), keeper); // address(this) is AG_Roles admin (set up above)

        // Proof 3: full deposit -> openStaged -> resolve (win) -> resolve (win, final) -> withdraw
        // flow, driven through the real orchestrator-deployed proxy sitting alongside the other 3
        // real modules (VM_DepositVault, AG_Roles, PR_SimplePaymentProcessor).
        usdc.mint(alice, 1_000_000_000); // $1,000

        vm.startPrank(alice);
        usdc.approve(address(vault), 100_000_000);
        vault.deposit(100_000_000);
        uint bookId = vault.openStaged(_plan(), _resolutionTimes());
        vm.stopPrank();

        vm.prank(keeper);
        vault.resolve(bookId, true); // win A: +$60

        vm.prank(keeper);
        vault.resolve(bookId, true); // win B (final): +$75 -> balance $235, all free

        assertTrue(vault.bookStatus(bookId) == VM_IOneBookVault.Status.COMPLETE);
        assertEq(vault.balance(alice), 235_000_000);
        assertEq(vault.available(alice), 235_000_000);

        vm.prank(alice);
        vault.withdraw(235_000_000);

        assertEq(vault.balance(alice), 0);
        assertEq(usdc.balanceOf(alice), 1_135_000_000); // 1000 - 100 + 235
    }
}
