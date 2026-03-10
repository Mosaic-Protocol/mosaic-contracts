// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import "forge-std/Script.sol";

// Interfaces
import {
    CP_IDeterministicDeployer
} from "@cp/interfaces/CP_IDeterministicDeployer.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";

// Contracts
import {CP_ProtocolAdmin} from "@cp/CP_ProtocolAdmin.sol";
import {CP_FeeRegistry} from "@cp/CP_FeeRegistry.sol";
import {CP_TransactionRelay} from "@cp/CP_TransactionRelay.sol";
import {CP_ModuleFactory} from "@cp/CP_ModuleFactory.sol";
import {CP_CoordinatorFactory} from "@cp/CP_CoordinatorFactory.sol";
import {CP_Beacon, CP_IBeacon} from "@cp/CP_Beacon.sol";
import {CP_WorkflowCoordinator} from "@cp/CP_WorkflowCoordinator.sol";
import {CP_Module} from "@cp/CP_Module.sol";
import {CP_DeterministicDeployer} from "@cp/CP_DeterministicDeployer.sol";

// Scripts
import {MosaicScript} from "script/utils/MosaicScript.s.sol";
import {MetadataCollection} from "script/utils/MetadataCollection.s.sol";

/**
 * @title Mosaic Deployment Script
 *
 * @dev Script to deploy the Mosaic protocol. Relies on certain contracts
 *      being deployed externally, like the DeterministicFactory - and the
 *      multisigs and treasury being set as well. These need to be set in the
 *      environment variables.
 *
 * @author Mosaic
 */
contract DeploymentScript is MosaicScript, MetadataCollection {
    address public communityMultisig = helperConfig.getCommunityMultisig();
    address public teamMultisig = helperConfig.getTeamMultisig();
    address public treasury = helperConfig.getTreasury();

    uint public governor_timelockPeriod = 1 weeks;

    function run() public {
        require(deployer != address(0), "Deployer address is not set");
        _loadDeploymentInfoFromJson();
        _setFallbackAddresses();
        _deployDeterministicFactory();
        _deployImplementation("CP_TransactionReverter");
        _deployGovernor();
        _deployAllSingletons();
        _deployImplementation("B_QuadraticFormula");
        _deployAllModules();
        _initializeSingletons();
        _saveDeploymentInfoToJson();
    }

    function _setFallbackAddresses() internal {
        if (communityMultisig == address(0)) {
            communityMultisig = deployer;
        }
        if (teamMultisig == address(0)) {
            teamMultisig = deployer;
        }
        if (treasury == address(0)) {
            treasury = deployer;
        }
        console2.log("Fallback addresses set");
    }

    function _deployGovernor()
        internal
        returns (address implementation, address beacon, address proxy)
    {
        implementation = _deployImplementation("CP_ProtocolAdmin");
        beacon = _deployBeaconWithSpecificOwner(
            metadata_CP_ProtocolAdmin, implementation, communityMultisig
        );

        (bool isDeployed, address expectedAddress,) =
            _isCurrentSingletonProxyCodeAlreadyDeployed(beacon);
        if (isDeployed) {
            proxy = expectedAddress;
        } else {
            proxy = _deployProxy("CP_ProtocolAdmin", beacon);
        }
        console2.log("Governor deployed");
    }

    function _deployAllSingletons() internal {
        _deploySingleton(metadata_CP_TransactionRelay);
        _deploySingleton(metadata_CP_FeeRegistry);
        _deploySingletonWithParameters(
            metadata_CP_ModuleFactory,
            abi.encode(
                implementationDeployments["CP_TransactionReverter"],
                proxyDeployments["CP_TransactionRelay"]
            )
        );
        _deploySingletonWithParameters(
            metadata_CP_CoordinatorFactory,
            abi.encode(proxyDeployments["CP_TransactionRelay"])
        );
        console2.log("All singletons deployed");
    }

    function _deployAllModules() internal {
        _deployModule(metadata_PR_V4LiquidityOperator);
        _deployModule(metadata_PR_SlugCoverageManager);
        _deployModule(metadata_PR_SlugCurveAmountCalculator_Quadratic);
        _deployModule(metadata_PR_SlugLiquidityParametersCalculator);
        _deployModule(metadata_PR_GraduationRangeManager);
        _deployModule(metadata_VM_Hook_CLMM);
        _deployModule(metadata_WF_HookClmm);
        _deployModule(metadata_AG_Roles);
        _deployModule(metadata_AG_TokenGatedRoles);
        _deployModule(metadata_AG_Voting);
        _deployModule(metadata_CP_EventBus);
        _deployModule(metadata_VM_DepositVault);
        _deployModule(metadata_VM_QuadraticVirtualSupplyRedemption);
        _deployModule(metadata_VM_QuadraticRedemptionRestricted);
        _deployModule(metadata_WF_Launchpad);
        _deployModule(metadata_WF_LaunchpadRequiresStaking);
        _deployModule(metadata_PR_ExpectingPayment);
        _deployModule(metadata_VM_QuadraticLaunchpad);
        _deployModule(metadata_PR_PoolCreatorUniswap);
        _deployModule(metadata_PR_BountyClient);
        _deployModule(metadata_PR_KPIRewarderClient);
        _deployModule(metadata_PR_PaymentRouterClient);
        _deployModule(metadata_PR_RecurringPaymentsClient);
        _deployModule(metadata_PR_StakingClient);
        _deployModule(metadata_VM_MultiAssetVault);
        _deployModule(metadata_VM_MultiAssetVaultRewarder);
        _deployModule(metadata_PR_ProportionalRewardStakingExternal);
        _deployModule(metadata_PR_LaunchpadCoordinatorBuilder);
        _deployModule(metadata_PR_SimplePaymentProcessor);
        _deployModule(metadata_PR_StreamingPaymentProcessor);
        _deployModule(metadata_WF_KPIRewarder);
        _deployModule(metadata_WF_Bounty);
        _deployModule(metadata_WF_Staking);
        _deployModuleWithParameters(
            metadata_CP_WorkflowCoordinator,
            abi.encode(proxyDeployments["CP_TransactionRelay"])
        );
        console2.log("All modules deployed");
    }

    function _initializeSingletons() internal {
        _initializeGovernor();
        _initializeFeeManager();
        _initializeTransactionForwarder();
        _initializeModuleFactory();
        _initializeOrchestratorFactory();
        console2.log("Singletons initialized");
    }

    function _isTransactionForwarderInitialized(
        address contractAddress,
        bytes4 initSelector
    ) internal view returns (bool) {
        // Try to call init() statically to check if it reverts with InvalidInitialization
        (bool success, bytes memory returnData) =
            contractAddress.staticcall(abi.encodeWithSelector(initSelector));

        // If the call reverts, check if it's InvalidInitialization error
        if (!success && returnData.length >= 4) {
            bytes4 errorSelector = bytes4(returnData);
            // InvalidInitialization() error selector: 0xf92ee8a9
            if (errorSelector == 0xf92ee8a9) {
                return true; // Already initialized
            }
        }
        return false; // Not initialized or different error
    }

    function _initializeGovernor() internal {
        address governorProxy = proxyDeployments["CP_ProtocolAdmin"];
        // Check if CP_ProtocolAdmin is already initialized by checking timelockPeriod
        if (CP_ProtocolAdmin(governorProxy).timelockPeriod() != 0) {
            console2.log("CP_ProtocolAdmin already initialized, skipping...");
            return;
        }

        vm.startBroadcast();
        {
            CP_ProtocolAdmin(governorProxy)
                .init(
                    communityMultisig,
                    teamMultisig,
                    governor_timelockPeriod,
                    proxyDeployments["CP_FeeRegistry"],
                    proxyDeployments["CP_ModuleFactory"]
                );
        }
        vm.stopBroadcast();
    }

    function _initializeFeeManager() internal {
        address governorProxy = proxyDeployments["CP_ProtocolAdmin"];

        // Check if CP_FeeRegistry is already initialized by checking maxFee
        if (CP_FeeRegistry(proxyDeployments["CP_FeeRegistry"]).maxFee() != 0) {
            console2.log("CP_FeeRegistry already initialized, skipping...");
            return;
        }

        vm.startBroadcast();
        {
            CP_FeeRegistry(proxyDeployments["CP_FeeRegistry"])
                .init(governorProxy, treasury, 100, 100);
        }
        vm.stopBroadcast();
    }

    function _initializeTransactionForwarder() internal {
        // Try to call init() statically to check if it reverts with InvalidInitialization
        (bool success, bytes memory returnData) = proxyDeployments["CP_TransactionRelay"].staticcall(
            abi.encodeWithSelector(CP_TransactionRelay.init.selector)
        );

        // If the call reverts, check if it's InvalidInitialization error
        if (!success && returnData.length >= 4) {
            bytes4 errorSelector = bytes4(returnData);
            // InvalidInitialization() error selector: 0xf92ee8a9
            if (errorSelector == 0xf92ee8a9) {
                console2.log(
                    "CP_TransactionRelay already initialized, skipping..."
                );
                return;
            }
        }

        vm.startBroadcast();
        {
            CP_TransactionRelay(proxyDeployments["CP_TransactionRelay"]).init();
        }
        vm.stopBroadcast();
    }

    function _initializeModuleFactory() internal {
        address governorProxy = proxyDeployments["CP_ProtocolAdmin"];

        // Check if CP_ModuleFactory is already initialized by checking governor
        if (
            CP_ModuleFactory(proxyDeployments["CP_ModuleFactory"]).governor()
                == address(0)
        ) {
            vm.startBroadcast();
            {
                CP_ModuleFactory(proxyDeployments["CP_ModuleFactory"])
                    .init(
                        governorProxy,
                        metadataToModuleFactory,
                        beaconToModuleFactory
                    );
            }
            vm.stopBroadcast();
        } else {
            _registerAllMissingLateBeacons();
            console2.log("All missing late beacons registered");
        }
    }

    function _initializeOrchestratorFactory() internal {
        address governorProxy = proxyDeployments["CP_ProtocolAdmin"];

        // Check if CP_CoordinatorFactory is already initialized by checking beacon
        if (
            address(
                    CP_CoordinatorFactory(
                            proxyDeployments["CP_CoordinatorFactory"]
                        ).beacon()
                ) != address(0)
        ) {
            console2.log(
                "CP_CoordinatorFactory already initialized, skipping..."
            );
            return;
        }

        vm.startBroadcast();
        {
            CP_CoordinatorFactory(proxyDeployments["CP_CoordinatorFactory"])
                .init(
                    governorProxy,
                    CP_IBeacon(beaconDeployments["CP_WorkflowCoordinator"]),
                    proxyDeployments["CP_ModuleFactory"]
                );
        }
        vm.stopBroadcast();
    }
}
