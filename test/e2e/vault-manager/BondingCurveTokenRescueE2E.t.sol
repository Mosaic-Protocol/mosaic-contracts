// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

import "forge-std/console.sol";

// Internal Dependencies
import {
    E2ETest,
    CP_ICoordinatorFactory,
    CP_IWorkflowCoordinator
} from "test/e2e/E2ETest.sol";

import {T_Issuance} from "@token/T_Issuance.sol";
import {PR_PaymentRouterClient} from "@pr/PR_PaymentRouterClient.sol";
import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
// SuT
import {
    VM_QuadraticVirtualSupplyRedemption,
    VM_IQuadraticVirtualSupplyRedemption
} from "@unitTest/vault-management/VM_QuadraticVirtualSupplyRedemption.t.sol";
import {B_IBondingCurve} from "@base/interfaces/B_IBondingCurve.sol";

contract BondingCurveTokenRescueE2E is E2ETest {
    // Module Configurations for the current E2E test. Should be filled during setUp() call.
    CP_ICoordinatorFactory.ModuleConfig[] moduleConfigurations;

    T_Issuance issuanceToken;

    VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties bc_properties;

    address alice = address(0xA11CE);
    uint aliceBuyAmount = 200_000e18;

    function setUp() public override {
        // Setup common E2E framework
        super.setUp();

        // Set Up individual Modules the E2E test is going to use and store their configurations:
        // NOTE: It's important to store the module configurations in order, since _create_E2E_Orchestrator() will copy from the array.
        // The order should be:
        //      moduleConfigurations[0]  => FundingManager
        //      moduleConfigurations[1]  => Authorizer
        //      moduleConfigurations[2]  => PaymentProcessor
        //      moduleConfigurations[3:] => Additional Logic Modules

        // FundingManager
        setUpBancorVirtualSupplyBondingCurveFundingManager();

        // B_QuadraticFormula 'formula' is instantiated in the E2EModuleRegistry

        issuanceToken = new T_Issuance(
            "Bonding Curve Token", "BCT", 18, type(uint).max - 1
        );
        issuanceToken.setMinter(address(this), true);

        bc_properties =
            VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties({
                    formula: address(formula),
                    reserveRatioForBuying: 333_333,
                    reserveRatioForSelling: 333_333,
                    buyFee: 0,
                    sellFee: 0,
                    buyIsOpen: true,
                    sellIsOpen: true,
                    initialIssuanceSupply: 10,
                    initialCollateralSupply: 30
                });

        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_VM_QuadraticVirtualSupplyRedemption,
                abi.encode(address(issuanceToken), bc_properties, token)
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
    }

    function test_e2e_TokenRescue() public {
        // address(this) creates a new orchestrator.
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false, independentUpdateAdmin: address(0)
            });

        CP_IWorkflowCoordinator orchestrator =
            _create_E2E_Orchestrator(workflowConfig, moduleConfigurations);

        VM_QuadraticVirtualSupplyRedemption fundingManager =
            VM_QuadraticVirtualSupplyRedemption(
                address(orchestrator.fundingManager())
            );

        issuanceToken.setMinter(address(fundingManager), true);

        // Mint some tokens to alice in order to fund the fundingmanager.

        // Alice will perform a very big initial buy.
        token.mint(alice, aliceBuyAmount);
        uint buf_minAmountOut =
            fundingManager.calculatePurchaseReturn(aliceBuyAmount); // buffer variable to store the minimum amount out on calls to the buy and sell functions

        vm.startPrank(alice);
        {
            // Approve tokens to orchestrator.
            token.approve(address(fundingManager), aliceBuyAmount);

            // Deposit tokens, i.e. fund the fundingmanager.
            fundingManager.buy(aliceBuyAmount, buf_minAmountOut);

            // After the deposit, alice received some amount of receipt tokens
            // from the fundingmanager.
            assertTrue(issuanceToken.balanceOf(alice) > 0);
        }
        vm.stopPrank();

        // --------------------------------------------------------------------------------
        // Start Token Rescue

        //Pause Buy and Sell functionality
        fundingManager.closeBuy();
        fundingManager.closeSell();

        // Stop minting of new tokens

        issuanceToken.setMinter(address(fundingManager), false);

        // Get the old BC Parameters and put in initial Collateral Supply correctly

        uint oldIssuanceSupply = fundingManager.getVirtualIssuanceSupply();
        uint oldCollateralSupply = fundingManager.getVirtualCollateralSupply();

        bc_properties.initialIssuanceSupply = oldIssuanceSupply;
        bc_properties.initialCollateralSupply = oldCollateralSupply;

        // Deploy new FM_BC with old Parameters, but dont link it to workflow yet

        address newBondingCurve = moduleFactory.createAndInitModule(
            metadata_VM_QuadraticVirtualSupplyRedemption,
            orchestrator,
            abi.encode(address(issuanceToken), bc_properties, address(token)),
            workflowConfig
        );

        // Create PaymentRouter
        setUpPaymentRouter();

        address paymentRouter = moduleFactory.createAndInitModule(
            metadata_PR_PaymentRouterClient,
            orchestrator,
            bytes(""),
            workflowConfig
        );

        // Add PaymentRouter to Orchestrator

        orchestrator.initiateAddModuleWithTimelock(paymentRouter);
        // wait for timelock to expire
        vm.warp(block.timestamp + 1 weeks);

        orchestrator.executeAddModule(paymentRouter);

        // Transfer all collateral to the new BC

        PR_PaymentRouterClient(paymentRouter)
            .grantModuleRole(
                PR_PaymentRouterClient(paymentRouter).PAYMENT_PUSHER_ROLE(),
                address(this)
            );

        PR_PaymentRouterClient(paymentRouter)
            .pushPayment(
                newBondingCurve, // recipient
                address(token), // token
                // This represented the allowed amount of collateral token to be transferred
                token.balanceOf(address(fundingManager))
                    - fundingManager.projectCollateralFeeCollected(), // amount
                block.timestamp, // startTime
                0, // cliff
                block.timestamp // endTime
            );

        // Initiate setting of new Funding Manager
        orchestrator.initiateSetFundingManagerWithTimelock(
            VM_IVaultManager(newBondingCurve)
        );

        // wait for timelock to expire
        vm.warp(block.timestamp + 1 weeks);

        orchestrator.executeSetFundingManager(VM_IVaultManager(newBondingCurve));

        // Enable Minting again for new BC

        issuanceToken.setMinter(newBondingCurve, true);

        // Open Buy and Sell functionality again
        fundingManager.openBuy();
        fundingManager.openSell();

        // Check if everything is setup correctly

        assertEq(address(orchestrator.fundingManager()), newBondingCurve);

        fundingManager = VM_QuadraticVirtualSupplyRedemption(newBondingCurve);

        assertEq(oldIssuanceSupply, fundingManager.getVirtualIssuanceSupply());
        assertEq(
            oldCollateralSupply, fundingManager.getVirtualCollateralSupply()
        );

        // Bob performs a buy
        address bob = address(0x606);
        uint bobBuyAmount = 5000e18;
        token.mint(bob, bobBuyAmount);
        buf_minAmountOut = fundingManager.calculatePurchaseReturn(bobBuyAmount);

        vm.startPrank(bob);
        {
            // Approve tokens to fundingmanager.
            token.approve(address(fundingManager), bobBuyAmount);

            // Deposit tokens, i.e. fund the fundingmanager.
            fundingManager.buy(bobBuyAmount, buf_minAmountOut);

            // After the deposit, bob received some amount of receipt tokens
            // from the fundingmanager.
            assertTrue(issuanceToken.balanceOf(bob) > 0);
        }
        vm.stopPrank();
    }
}
