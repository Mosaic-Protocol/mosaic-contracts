// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

import "forge-std/console.sol";

// SuT
import {AG_Roles} from "@ag/AG_Roles.sol";

// Internal Dependencies
import {
    E2ETest,
    CP_ICoordinatorFactory,
    CP_IWorkflowCoordinator
} from "test/e2e/E2ETest.sol";

import {VM_DepositVault} from "@vm/VM_DepositVault.sol";

import {PR_BountyClient, PR_IBountyClient} from "@pr/PR_BountyClient.sol";
import {
    CP_TransactionRelay,
    CP_ITransactionRelay,
    ERC2771ForwarderUpgradeable
} from "@cp/CP_TransactionRelay.sol";

contract MetaTxAndMulticallE2E is E2ETest {
    // Module Configurations for the current E2E test. Should be filled during setUp() call.
    CP_ICoordinatorFactory.ModuleConfig[] moduleConfigurations;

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
        setUpDepositVaultFundingManager();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_VM_DepositVault, abi.encode(address(token))
            )
        );

        // Authorizer
        setUpTokenGatedRoleAuthorizer();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_AG_TokenGatedRoles,
                abi.encode(address(this), address(this))
            )
        );

        // PaymentProcessor
        setUpSimplePaymentProcessor();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_PR_SimplePaymentProcessor, bytes("")
            )
        );

        // Additional Logic Modules
        setUpBountyClient();
        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_PR_BountyClient, bytes("")
            )
        );
    }

    function test_e2e_SendMetaTransaction() public {
        //--------------------------------------------------------------------------
        // CP_WorkflowCoordinator Initialization
        //--------------------------------------------------------------------------

        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false, independentUpdateAdmin: address(0)
            });

        CP_IWorkflowCoordinator orchestrator =
            _create_E2E_Orchestrator(workflowConfig, moduleConfigurations);

        //--------------------------------------------------------------------------
        // Module E2E Test
        //--------------------------------------------------------------------------

        //-----------------------------------------------------
        // Create signer

        uint signerPrivateKey = 0xa11ce;
        address signer = vm.addr(signerPrivateKey);

        //-----------------------------------------------------
        // Call Function without role
        // In this example we're gonna call the rebasing fundingmanagers deposit function

        // Lets get the fundingmanager address
        address fundingManager = address(orchestrator.fundingManager());

        // lets define how much he wants to deposit
        uint depositAmount = 1000;
        // For this to work the signer would have to have that amount of tokens
        token.mint(signer, depositAmount);
        // and the token transferal approved before
        vm.prank(signer);
        token.approve(fundingManager, depositAmount);

        // We create a simplyfied ForwardRequest without the signature
        ERC2771ForwarderUpgradeable.ForwardRequestData memory req =
            ERC2771ForwarderUpgradeable.ForwardRequestData({
                from: signer,
                to: fundingManager,
                value: 0,
                // This should be approximately be the gas value of the called function in this case the deposit function
                gas: 1_000_000,
                // This is the timestamp after which the request is not executable anymore.
                deadline: uint48(block.timestamp + 1 weeks),
                data: abi.encodeWithSignature(
                    "deposit(uint256)", depositAmount
                ),
                // This has to be empty until we create the signature
                signature: bytes("")
            });

        // Create the digest needed to create the signature
        bytes32 digest = forwarder.createDigest(req);

        // Create Signature with digest (This has to be handled by the frontend)
        vm.prank(signer);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(signerPrivateKey, digest);
        bytes memory signature = abi.encodePacked(r, s, v);

        req.signature = signature;

        // Do call
        forwarder.execute(req);

        // Check if successful
        assertEq(
            VM_DepositVault(fundingManager).token().balanceOf(fundingManager),
            depositAmount
        );

        //-----------------------------------------------------
        // Call Function with role
        // In this example we're gonna call the bountyManagers createBounty Function
        // The function needs a role to access it

        // Lets get the bountyClient address
        PR_BountyClient bountyClient;

        address[] memory modulesList = orchestrator.listModules();
        for (uint i; i < modulesList.length; ++i) {
            try PR_IBountyClient(modulesList[i]).isExistingBountyId(0) returns (
                bool
            ) {
                bountyClient = PR_BountyClient(modulesList[i]);
                break;
            } catch {
                continue;
            }
        }
        // Give the signer address the according role
        bountyClient.grantModuleRole(bountyClient.BOUNTY_ISSUER_ROLE(), signer);

        // Then we need to create the ForwardRequest
        req = ERC2771ForwarderUpgradeable.ForwardRequestData({
            from: signer,
            to: address(bountyClient),
            value: 0,
            // This should be approximately be the gas value of the called function in this case the addBounty function
            gas: 1_000_000,
            deadline: uint48(block.timestamp + 1 weeks),
            data: abi.encodeWithSignature(
                "addBounty(uint256,uint256,bytes)",
                100e18, // minimumPayoutAmount
                500e18, // maximumPayoutAmount
                bytes("This is a test bounty") // details
            ),
            // This has to be empty until we create the signature
            signature: bytes("")
        });

        // Create the digest needed to create the signature
        digest = forwarder.createDigest(req);

        // Create Signature with digest (This has to be handled by the frontend)
        vm.prank(signer);
        (v, r, s) = vm.sign(signerPrivateKey, digest);
        signature = abi.encodePacked(r, s, v);

        req.signature = signature;

        // Do call
        forwarder.execute(req);

        // Check if successful
        assertTrue(bountyClient.isExistingBountyId(1));
    }

    function test_e2e_SendMulticall() public {
        //--------------------------------------------------------------------------
        // CP_WorkflowCoordinator Initialization
        //--------------------------------------------------------------------------

        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            CP_ICoordinatorFactory.WorkflowConfig({
                independentUpdates: false, independentUpdateAdmin: address(0)
            });

        CP_IWorkflowCoordinator orchestrator =
            _create_E2E_Orchestrator(workflowConfig, moduleConfigurations);

        // lets use this example user
        address user = address(0xBEEF);

        // for the multicall to work we need to collect all the individual calls we want to make
        // For this we use an array of Singlecall Structs from the Transaction Forwarder
        CP_ITransactionRelay.SingleCall[] memory callCollection =
            new CP_ITransactionRelay.SingleCall[](2);

        //-----------------------------------------------------
        // Call Function without role
        // In this example we're gonna call the rebasing fundingmanagers deposit function

        // Lets get the fundingmanager address
        address fundingManager = address(orchestrator.fundingManager());

        // lets define how much he wants to deposit
        uint depositAmount = 1000;
        // For this to work the signer would have to have that amount of tokens
        token.mint(user, depositAmount);
        // and the token transferal approved before
        vm.prank(user);
        token.approve(fundingManager, depositAmount);

        // We create a call struct containing the call we want to make
        CP_ITransactionRelay.SingleCall memory call1 =
            CP_ITransactionRelay.SingleCall({
                // target of the call should be the fundingmanager
                target: fundingManager,
                // We dont allow the call to fail. In some circumstances this might be useful though
                allowFailure: false,
                // The encoded data of the call we want to make
                callData: abi.encodeWithSignature(
                    "deposit(uint256)", depositAmount
                )
            });

        // Put the call into our call collection
        callCollection[0] = call1;

        //-----------------------------------------------------
        // Call Function with role
        // In this example we're gonna call the bountyManagers createBounty Function
        // The function needs a role to access it

        // Lets get the bountyClient address
        PR_BountyClient bountyClient;

        address[] memory modulesList = orchestrator.listModules();
        for (uint i; i < modulesList.length; ++i) {
            try PR_IBountyClient(modulesList[i]).isExistingBountyId(0) returns (
                bool
            ) {
                bountyClient = PR_BountyClient(modulesList[i]);
                break;
            } catch {
                continue;
            }
        }

        // Give the signer address the according role
        bountyClient.grantModuleRole(bountyClient.BOUNTY_ISSUER_ROLE(), user);

        // We create a call struct containing the call we want to make
        CP_ITransactionRelay.SingleCall memory call2 =
            CP_ITransactionRelay.SingleCall({
                // target of the call should be the fundingmanager
                target: address(bountyClient),
                // We dont allow the call to fail. In some circumstances this might be useful though
                allowFailure: false,
                // The encoded data of the call we want to make
                callData: abi.encodeWithSignature(
                    "addBounty(uint256,uint256,bytes)",
                    100e18, // minimumPayoutAmount
                    500e18, // maximumPayoutAmount
                    bytes("This is a test bounty") // details
                )
            });

        // Put the call into our call collection
        callCollection[1] = call2;

        // Do the multiCall
        // !!! the user has to make the call
        vm.prank(user);
        forwarder.executeMulticall(callCollection);

        // Check if successful
        // For the fundingmanager
        assertEq(
            VM_DepositVault(fundingManager).token().balanceOf(fundingManager),
            depositAmount
        );
        // For the bountyClient
        assertTrue(bountyClient.isExistingBountyId(1));
    }
}
