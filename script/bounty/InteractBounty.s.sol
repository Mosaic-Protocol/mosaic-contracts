// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "forge-std/console.sol";

// Scripts
import {MosaicScript} from "script/utils/MosaicScript.s.sol";

// Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {PR_IBountyClient} from "@pr/interfaces/PR_IBountyClient.sol";
import {PR_BountyClient} from "@pr/PR_BountyClient.sol";
import {AG_IAuthorizer} from "@ag/interfaces/AG_IAuthorizer.sol";
import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {VM_IDepositVault} from "@vm/interfaces/VM_IDepositVault.sol";

// Libraries
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

/**
 * @title InteractBounty Script
 *
 * @notice Demonstrates the full lifecycle of interacting with a deployed Bounty workflow:
 *         1. Add a bounty
 *         2. Add a claim with contributors
 *         3. Verify the claim
 *
 * @dev Requires a deployed Bounty workflow instance (run CreateBountyWorkflow.s.sol first)
 *
 * @author Mosaic
 */
contract InteractBounty is MosaicScript {
    // ==========================================================================
    // Constants - Mainnet Addresses
    address public USDC = helperConfig.getUsdc();

    // ==========================================================================
    // State

    CP_IWorkflowCoordinator public bountyOrchestrator;
    PR_IBountyClient public bountyClient;
    AG_IAuthorizer public authorizer;

    // ==========================================================================
    // Main Entry Point

    function run() external {
        require(deployer != address(0), "Deployer address is not set");
        _loadDeploymentInfoFromJson();

        // Find the most recently created Bounty workflow
        _findBountyClient();

        vm.startBroadcast();

        // Fund the orchestrator
        _fundOrchestrator();

        // Grant roles
        _grantRoles();

        // Add a bounty
        uint bountyId = _addBounty();

        // Add a claim
        uint claimId = _addClaim(bountyId);

        // Verify the claim
        _verifyClaim(claimId);

        vm.stopBroadcast();

        console.log("===========================================");
        console.log("Bounty Interaction Complete!");
        console.log("===========================================");
    }

    // ==========================================================================
    // Internal Functions

    function _findBountyClient() internal {
        console.log("===========================================");
        console.log("Finding Bounty Client...");
        console.log("===========================================");

        // Find orchestrator with Bounty Client module
        address orchAddr = _findLatestOrchestratorWithInterface(
            type(PR_IBountyClient).interfaceId
        );
        require(
            orchAddr != address(0),
            "No Bounty Orchestrator found. Run CreateBountyWorkflow.s.sol first."
        );

        bountyOrchestrator = CP_IWorkflowCoordinator(orchAddr);

        // Find the Bounty Client module within the orchestrator
        address bountyClientAddr = L_DependencyReceiver.findModuleByInterface(
            bountyOrchestrator, type(PR_IBountyClient).interfaceId
        );
        require(
            bountyClientAddr != address(0), "Bounty Client module not found"
        );

        bountyClient = PR_IBountyClient(bountyClientAddr);
        authorizer = AG_IAuthorizer(address(bountyOrchestrator.authorizer()));

        console.log("Orchestrator:", orchAddr);
        console.log("Bounty Client:", bountyClientAddr);
        console.log("Authorizer:", address(authorizer));
    }

    function _fundOrchestrator() internal {
        console.log("===========================================");
        console.log("Funding Orchestrator...");
        console.log("===========================================");

        // Deposit tokens into the funding manager
        uint depositAmount = 1000e6; // 1000 USDC

        VM_IDepositVault fundingManager =
            VM_IDepositVault(address(bountyOrchestrator.fundingManager()));

        IERC20(USDC).approve(address(fundingManager), depositAmount);
        fundingManager.deposit(depositAmount);

        console.log("Deposited:", depositAmount, "USDC");
    }

    function _grantRoles() internal {
        console.log("===========================================");
        console.log("Granting Roles...");
        console.log("===========================================");

        // Grant BOUNTY_ISSUER, CLAIMANT, and VERIFIER roles to deployer
        PR_BountyClient bc = PR_BountyClient(address(bountyClient));
        bc.grantModuleRole(bc.BOUNTY_ISSUER_ROLE(), deployer);
        bc.grantModuleRole(bc.CLAIMANT_ROLE(), deployer);
        bc.grantModuleRole(bc.VERIFIER_ROLE(), deployer);

        console.log("Granted all roles to deployer:", deployer);
    }

    function _addBounty() internal returns (uint bountyId) {
        console.log("===========================================");
        console.log("Adding Bounty...");
        console.log("===========================================");

        uint minimumPayoutAmount = 100e6; // 100 USDC
        uint maximumPayoutAmount = 500e6; // 500 USDC
        bytes memory details = "Complete the smart contract audit";

        bountyId = bountyClient.addBounty(
            minimumPayoutAmount, maximumPayoutAmount, details
        );

        console.log("Bounty Created! ID:", bountyId);
        console.log("Min Payout:", minimumPayoutAmount);
        console.log("Max Payout:", maximumPayoutAmount);
    }

    function _addClaim(uint bountyId) internal returns (uint claimId) {
        console.log("===========================================");
        console.log("Adding Claim...");
        console.log("===========================================");

        // Define contributors (split 60/40)
        PR_IBountyClient.Contributor[] memory contributors =
            new PR_IBountyClient.Contributor[](2);

        contributors[0] = PR_IBountyClient.Contributor({
            addr: address(0xA11CE),
            claimAmount: 180e6 // 180 USDC (60%)
        });

        contributors[1] = PR_IBountyClient.Contributor({
            addr: address(0xB0B),
            claimAmount: 120e6 // 120 USDC (40%)
        });

        bytes memory claimDetails =
            "Completed audit with high-severity findings";

        claimId = bountyClient.addClaim(bountyId, contributors, claimDetails);

        console.log("Claim Created! ID:", claimId);
        console.log("Total Claim Amount: 300000000");
    }

    function _verifyClaim(uint claimId) internal {
        console.log("===========================================");
        console.log("Verifying Claim...");
        console.log("===========================================");

        // Get the claim to retrieve contributors
        PR_IBountyClient.Claim memory claim =
            bountyClient.getClaimInformation(claimId);

        // Verify the claim (triggers payout)
        bountyClient.verifyClaim(claimId, claim.contributors);

        console.log("Claim Verified! Payouts executed.");
        console.log("Alice (0xA11CE) received: 180 USDC");
        console.log("Bob (0xB0B) received: 120 USDC");
    }
}
