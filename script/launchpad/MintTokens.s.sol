// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import {IERC165} from "forge-std/interfaces/IERC165.sol";

// Scripts
import {MosaicScript} from "script/utils/MosaicScript.s.sol";
import {MetadataCollection} from "script/utils/MetadataCollection.s.sol";

// Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
import {
    WF_ILaunchpadRequiresStaking
} from "@wf/interfaces/WF_ILaunchpadRequiresStaking.sol";
import {
    PR_IPaymentRouterClient
} from "@pr/interfaces/PR_IPaymentRouterClient.sol";
import {
    VM_IQuadraticVirtualSupplyRedemption
} from "@vm/interfaces/VM_IQuadraticVirtualSupplyRedemption.sol";
import {PR_IExpectingPayment} from "@pr/interfaces/PR_IExpectingPayment.sol";

// Contracts
import {CP_CoordinatorFactory} from "@cp/CP_CoordinatorFactory.sol";
import {CP_ModuleFactory} from "@cp/CP_ModuleFactory.sol";
import {WF_LaunchpadRequiresStaking} from "@wf/WF_LaunchpadRequiresStaking.sol";
import {PR_PaymentRouterClient} from "@pr/PR_PaymentRouterClient.sol";
import {
    VM_QuadraticLaunchpadRequiresFactory
} from "@vm/VM_QuadraticLaunchpadRequiresFactory.sol";
import {PR_ExpectingPayment} from "@pr/PR_ExpectingPayment.sol";
import {
    PR_StreamingPaymentProcessor
} from "@pr/PR_StreamingPaymentProcessor.sol";
import {T_Issuance} from "@token/T_Issuance.sol";
import {B_QuadraticFormula} from "@base/B_QuadraticFormula.sol";

// External
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {
    IUniswapV3Factory
} from "@uniswap/v3-core/contracts/interfaces/IUniswapV3Factory.sol";
import {
    IUniswapV3Pool
} from "@uniswap/v3-core/contracts/interfaces/IUniswapV3Pool.sol";
import {
    INonfungiblePositionManager
} from "@etherex/CL/periphery/interfaces/INonfungiblePositionManager.sol";
import {
    PR_IUniswapV3PoolCreator
} from "@pr/interfaces/PR_IUniswapV3PoolCreator.sol";

// Mocks
import {ERC20Mock} from "test/utils/mocks/ERC20Mock.sol";

contract MintTokens is MosaicScript, MetadataCollection {
    address private orchestrator;
    address private launchpadToken;

    address private testUser2 = 0x7a762726ABD015c2ceFBF4fd60d1F5e53BF4dfB8; // Account #2

    function run() external {
        _loadDeploymentInfoFromJson();
        orchestrator = _findLatestOrchestratorWithInterface(
            type(WF_ILaunchpadRequiresStaking).interfaceId
        );
        launchpadToken = _getLaunchpadTokenFromOrchestrator();

        vm.startBroadcast(deployer);
        // Mint tokens for deployer (always using mock token)
        ERC20Mock(launchpadToken).mint(testUser2, 100_000e18);
        console2.log("Minted 100000e18 LAUNCHPAD tokens for testUser2");
        vm.stopBroadcast();
    }

    /**
     * @notice Get the LAUNCHPAD token address from the orchestrator's funding manager
     * @dev Retrieves the token address from the funding manager module of the orchestrator
     * @return The address of the LAUNCHPAD token
     */
    function _getLaunchpadTokenFromOrchestrator()
        internal
        view
        returns (address)
    {
        require(orchestrator != address(0), "Orchestrator not found");

        CP_IWorkflowCoordinator orch = CP_IWorkflowCoordinator(orchestrator);
        VM_IVaultManager fundingManager = orch.fundingManager();

        // Get the token from the funding manager using the token() method
        return address(fundingManager.token());
    }
}
