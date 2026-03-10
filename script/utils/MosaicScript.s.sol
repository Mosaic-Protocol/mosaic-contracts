// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";

// Interfaces
import {
    CP_IDeterministicDeployer
} from "@cp/interfaces/CP_IDeterministicDeployer.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {CP_IProtocolAdmin} from "@cp/interfaces/CP_IProtocolAdmin.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {IERC165} from "forge-std/interfaces/IERC165.sol";
import {
    B_IDependencyReceiver
} from "@base/interfaces/B_IDependencyReceiver.sol";
import {CP_IModuleFactory} from "@cp/interfaces/CP_IModuleFactory.sol";
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

// Contracts
import {CP_Beacon, CP_IBeacon} from "@cp/CP_Beacon.sol";
import {CP_DeterministicDeployer} from "@cp/CP_DeterministicDeployer.sol";

// Scripts
import {HelperConfig} from "script/utils/HelperConfig.s.sol";

/**
 * @title DeploymentJsonWriter
 * @dev Simple contract to aggregate deployment information and generate JSON
 */
contract MosaicScript is Script {
    mapping(string => address) public implementationDeployments; // all implementations deployed
    mapping(string => address) public beaconDeployments; // all beacons deployed
    mapping(string => address) public proxyDeployments; // all proxies deployed

    CP_IModule.Metadata[] metadataToModuleFactory; // metadata to be registered to module factory
    CP_IBeacon[] beaconToModuleFactory; // beacons to be registered to module factory
    string[] implementationNames; // all implementations deployed, used for JSON output

    HelperConfig public helperConfig = new HelperConfig();
    address public deployer = helperConfig.getDeployer();

    bytes32 public factorySalt =
        keccak256(abi.encodePacked("mosaic-deployment-1"));

    bool public isLocal =
        (keccak256(abi.encodePacked(vm.envString("RPC_URL")))
            == keccak256(abi.encodePacked(vm.envString("LOCAL_URL"))));

    function _deploySingleton(CP_IModule.Metadata memory metadata)
        internal
        returns (address implementation, address beacon, address proxy)
    {
        return _deploySingletonWithParameters(metadata, bytes(""));
    }

    function _deploySingletonWithParameters(
        CP_IModule.Metadata memory metadata,
        bytes memory parameters
    ) internal returns (address implementation, address beacon, address proxy) {
        implementation =
            _deployImplementationWithParameters(metadata.title, parameters);
        beacon = _deployBeacon(metadata, implementation);
        console2.log("Beacon of singleton deployed: ", metadata.title);

        (bool isDeployed, address expectedAddress,) =
            _isCurrentSingletonProxyCodeAlreadyDeployed(beacon);
        if (isDeployed) {
            proxy = expectedAddress;
        } else {
            proxy = _deployProxy(metadata.title, beacon);
        }
        console2.log("Singleton deployed: ", metadata.title);
    }

    function _deployModule(CP_IModule.Metadata memory metadata)
        internal
        returns (address implementation, address beacon)
    {
        return _deployModuleWithParameters(metadata, bytes(""));
    }

    function _deployModuleWithParameters(
        CP_IModule.Metadata memory metadata,
        bytes memory parameters
    ) internal returns (address implementation, address beacon) {
        implementation =
            _deployImplementationWithParameters(metadata.title, parameters);
        beacon = _deployBeacon(metadata, implementation);
        console2.log("Module deployed: ", metadata.title);
    }

    function _deployImplementation(string memory implementationName)
        internal
        returns (address implementation)
    {
        return _deployImplementationWithParameters(
            implementationName, bytes("")
        );
    }

    function _deployImplementationWithParameters(
        string memory implementationName,
        bytes memory parameters
    ) internal returns (address implementation) {
        (bool isDeployed, address expectedAddress, bytes memory code) = _isCurrentImplementationCodeAlreadyDeployed(
            implementationName, parameters
        );

        if (isDeployed) {
            implementation = expectedAddress;
        } else {
            vm.startBroadcast();
            {
                implementation = CP_IDeterministicDeployer(
                        implementationDeployments["CP_DeterministicDeployer"]
                    ).deployWithCreate2(factorySalt, code);
            }
            vm.stopBroadcast();
        }
        _storeImplementationToVariables(implementationName, implementation);
    }

    function _deployImplementationWithCustomCode(
        string memory implementationName,
        bytes memory customCode
    ) internal returns (address implementation) {
        vm.startBroadcast();
        {
            implementation = CP_IDeterministicDeployer(
                    implementationDeployments["CP_DeterministicDeployer"]
                ).deployWithCreate2(factorySalt, abi.encodePacked(customCode));
        }
        vm.stopBroadcast();
        _storeImplementationToVariables(implementationName, implementation);
    }

    function _deployBeacon(
        CP_IModule.Metadata memory metadata,
        address implementation
    ) internal returns (address beacon) {
        beacon = _deployBeaconWithSpecificOwner(
            metadata, implementation, proxyDeployments["CP_ProtocolAdmin"]
        );
        beaconToModuleFactory.push(CP_IBeacon(beacon));
        metadataToModuleFactory.push(metadata);
    }

    function _deployBeaconWithSpecificOwner(
        CP_IModule.Metadata memory metadata,
        address implementation,
        address owner
    ) public returns (address beacon) {
        (bool isDeployed, address expectedAddress, bytes memory code) =
            _isCurrentBeaconCodeAlreadyDeployed(metadata, implementation, owner);
        if (isDeployed) {
            beacon = expectedAddress;
        } else {
            vm.startBroadcast();
            {
                beacon = CP_IDeterministicDeployer(
                        implementationDeployments["CP_DeterministicDeployer"]
                    ).deployWithCreate2(factorySalt, code);
            }
            vm.stopBroadcast();
        }
        beaconDeployments[metadata.title] = beacon;
    }

    function _deployProxy(string memory implementationName, address beacon)
        internal
        returns (address proxy)
    {
        vm.startBroadcast();
        {
            proxy = CP_IDeterministicDeployer(
                    implementationDeployments["CP_DeterministicDeployer"]
                )
                .deployWithCreate2(
                    factorySalt,
                    abi.encodePacked(
                        vm.getCode("CP_BeaconProxy.sol:CP_BeaconProxy"),
                        abi.encode(CP_Beacon(beacon))
                    )
                );
        }
        vm.stopBroadcast();
        proxyDeployments[implementationName] = proxy;
    }

    // Register a beacon that wasn't deployed with the protocol (e.g. for late-deployed modules)
    function _registerLateBeacon(CP_IModule.Metadata memory metadata) internal {
        vm.startBroadcast();
        {
            CP_IProtocolAdmin(proxyDeployments["CP_ProtocolAdmin"])
                .registerMetadataInModuleFactory(
                    metadata, CP_IBeacon(beaconDeployments[metadata.title])
                );
        }
        vm.stopBroadcast();
    }

    function _registerAllMissingLateBeacons() internal {
        CP_IModuleFactory moduleFactory =
            CP_IModuleFactory(proxyDeployments["CP_ModuleFactory"]);
        for (uint i = 0; i < metadataToModuleFactory.length; i++) {
            (CP_IBeacon oldBeacon,) =
                moduleFactory.getBeaconAndId(metadataToModuleFactory[i]);
            if (address(oldBeacon) == address(0)) {
                _registerLateBeacon(metadataToModuleFactory[i]);
            } else if (
                address(oldBeacon)
                    != beaconDeployments[metadataToModuleFactory[i].title]
            ) {
                revert(
                    string.concat(
                        "Registered Beacon mismatch. Deploy again with a greater version.\n Registered Beacon: ",
                        vm.toString(address(oldBeacon)),
                        "\n Deployed Beacon: ",
                        vm.toString(
                            beaconDeployments[metadataToModuleFactory[i].title]
                        ),
                        "\n Metadata title: ",
                        metadataToModuleFactory[i].title,
                        "\n Metadata major version: ",
                        vm.toString(metadataToModuleFactory[i].majorVersion),
                        "\n Metadata minor version: ",
                        vm.toString(metadataToModuleFactory[i].minorVersion),
                        "\n Metadata patch version: ",
                        vm.toString(metadataToModuleFactory[i].patchVersion)
                    )
                );
            }
        }
    }

    function _deployDeterministicFactory() internal {
        if (implementationDeployments["CP_DeterministicDeployer"] == address(0))
        {
            vm.startBroadcast();
            {
                address deterministicFactory =
                    address(new CP_DeterministicDeployer(deployer));
                CP_DeterministicDeployer(deterministicFactory)
                    .setAllowedDeployer(deployer);

                _storeImplementationToVariables(
                    "CP_DeterministicDeployer", deterministicFactory
                );
                console2.log("Deterministic factory deployed");
            }
            vm.stopBroadcast();
        }
    }

    function _saveDeploymentInfoToJson() internal {
        string memory filename = isLocal ? "local" : vm.toString(block.chainid);
        string memory json = "{";

        for (uint i = 0; i < implementationNames.length; i++) {
            if (i > 0) {
                json = string.concat(json, ",");
            }

            string memory title = implementationNames[i];
            json = string.concat(json, '"', title, '": {');

            json = string.concat(
                json,
                '"implementation": "',
                vm.toString(implementationDeployments[title]),
                '"'
            );

            if (beaconDeployments[title] != address(0)) {
                json = string.concat(
                    json,
                    ',"beacon": "',
                    vm.toString(beaconDeployments[title]),
                    '"'
                );
            }

            if (proxyDeployments[title] != address(0)) {
                json = string.concat(
                    json,
                    ',"proxy": "',
                    vm.toString(proxyDeployments[title]),
                    '"'
                );
            }

            json = string.concat(json, "}");
        }

        json = string.concat(json, "}");

        vm.writeFile(
            string.concat("./deployedAddresses/", filename, ".json"), json
        );
        console2.log("Deployment info saved to JSON");
    }

    function _loadDeploymentInfoFromJson() internal {
        string memory filename = isLocal ? "local" : vm.toString(block.chainid);
        string memory filePath =
            string.concat("./deployedAddresses/", filename, ".json");

        try vm.readFile(filePath) returns (string memory jsonContent) {
            // Get all contract names (keys) from the JSON
            string[] memory contractNames = vm.parseJsonKeys(jsonContent, "");

            // Clear existing arrays (if any)
            delete implementationNames;

            // Load data for each contract
            for (uint i = 0; i < contractNames.length; i++) {
                string memory contractName = contractNames[i];

                // Read implementation address (required)
                try vm.parseJsonAddress(
                    jsonContent,
                    string.concat(".", contractName, ".implementation")
                ) returns (
                    address implAddr
                ) {
                    _storeImplementationToVariables(contractName, implAddr);
                } catch {
                    console2.log(
                        "Warning: Failed to read implementation for:",
                        contractName
                    );
                    continue;
                }

                // Read beacon address (optional)
                try vm.parseJsonAddress(
                    jsonContent, string.concat(".", contractName, ".beacon")
                ) returns (
                    address beaconAddr
                ) {
                    if (beaconAddr != address(0)) {
                        beaconDeployments[contractName] = beaconAddr;
                    }
                } catch {
                    // Beacon is optional, so we ignore errors
                }

                // Read proxy address (optional)
                try vm.parseJsonAddress(
                    jsonContent, string.concat(".", contractName, ".proxy")
                ) returns (
                    address proxyAddr
                ) {
                    if (proxyAddr != address(0)) {
                        proxyDeployments[contractName] = proxyAddr;
                    }
                } catch {
                    // Proxy is optional, so we ignore errors
                }
            }

            console2.log(
                "Deployment info loaded from JSON:",
                uint(implementationNames.length),
                "contracts"
            );
        } catch {
            console2.log(
                "Warning: Failed to load deployment info from JSON file:",
                filePath
            );
        }
    }

    /**
     * @notice Find the first orchestrator that has a module supporting _interfaceId interface
     * @dev Searches through all orchestrators created by the factory to find the first one
     *      that has a module with the _interfaceId interface
     * @param _interfaceId The interface ID to search for
     * @return The address of the first orchestrator with the _interfaceId interface, or address(0) if none found
     */
    function _findLatestOrchestratorWithInterface(bytes4 _interfaceId)
        internal
        view
        returns (address)
    {
        CP_ICoordinatorFactory factory = CP_ICoordinatorFactory(
            proxyDeployments["CP_CoordinatorFactory"]
        );
        uint orchestratorCount = factory.getOrchestratorIDCounter();

        // Start from the most recent orchestrator and work backwards
        for (uint i = orchestratorCount; i >= 1; i--) {
            address orchestratorAddress = factory.getOrchestratorByID(i);
            if (orchestratorAddress != address(0)) {
                CP_IWorkflowCoordinator orch =
                    CP_IWorkflowCoordinator(orchestratorAddress);
                address launchpadFactory =
                    L_DependencyReceiver.findModuleByInterface(
                        orch, _interfaceId
                    );
                if (launchpadFactory != address(0)) {
                    return orchestratorAddress;
                }
            }
        }

        return address(0);
    }

    function _supplyDependencies(address orchestrator_) internal {
        CP_IWorkflowCoordinator orchestrator =
            CP_IWorkflowCoordinator(orchestrator_);
        address[] memory modules = orchestrator.listModules();
        for (uint i = 0; i < modules.length; i++) {
            if (IERC165(modules[i])
                    .supportsInterface(type(B_IDependencyReceiver).interfaceId))
            {
                B_IDependencyReceiver dependencyReceiver =
                    B_IDependencyReceiver(modules[i]);
                address[] memory dependencies =
                    L_DependencyReceiver.findAllDependencies(
                        dependencyReceiver, orchestrator
                    );
                vm.startBroadcast();
                {
                    dependencyReceiver.supplyDependencies(dependencies);
                }
                vm.stopBroadcast();
            }
        }
    }

    function _getImplementationCode(
        string memory implementationName,
        bytes memory parameters
    ) internal view returns (bytes memory code) {
        return abi.encodePacked(
            vm.getCode(
                string.concat(implementationName, ".sol:", implementationName)
            ),
            parameters
        );
    }

    function _getBeaconCode(
        CP_IModule.Metadata memory metadata,
        address implementation,
        address owner
    ) public view returns (bytes memory code) {
        return abi.encodePacked(
            vm.getCode("CP_Beacon.sol:CP_Beacon"),
            abi.encode(
                implementationDeployments["CP_TransactionReverter"],
                owner,
                metadata.majorVersion,
                implementation,
                metadata.minorVersion,
                metadata.patchVersion
            )
        );
    }

    function _getSingletonProxyCode(address beacon)
        public
        view
        returns (bytes memory code)
    {
        return abi.encodePacked(
            vm.getCode("CP_BeaconProxy.sol:CP_BeaconProxy"),
            abi.encode(CP_Beacon(beacon))
        );
    }

    function _getExpectedAddress(bytes memory code)
        internal
        view
        returns (address expectedAddress)
    {
        CP_IDeterministicDeployer factory = CP_IDeterministicDeployer(
            implementationDeployments["CP_DeterministicDeployer"]
        );

        expectedAddress = factory.computeCreate2Address(
            factorySalt, factory.getCodeHash(code)
        );
    }

    function _isAddressDeployed(address addr) internal view returns (bool) {
        return addr.code.length > 0;
    }

    function _isCurrentImplementationCodeAlreadyDeployed(
        string memory implementationName,
        bytes memory parameters
    )
        internal
        view
        returns (bool isDeployed, address expectedAddress, bytes memory code)
    {
        code = _getImplementationCode(implementationName, parameters);

        expectedAddress = _getExpectedAddress(code);

        isDeployed = _isAddressDeployed(expectedAddress);
    }

    function _isCurrentBeaconCodeAlreadyDeployed(
        CP_IModule.Metadata memory metadata,
        address implementation,
        address owner
    )
        internal
        view
        returns (bool isDeployed, address expectedAddress, bytes memory code)
    {
        code = _getBeaconCode(metadata, implementation, owner);

        expectedAddress = _getExpectedAddress(code);

        isDeployed = _isAddressDeployed(expectedAddress);
    }

    function _isCurrentSingletonProxyCodeAlreadyDeployed(address beacon)
        internal
        view
        returns (bool isDeployed, address expectedAddress, bytes memory code)
    {
        code = _getSingletonProxyCode(beacon);

        expectedAddress = _getExpectedAddress(code);

        isDeployed = _isAddressDeployed(expectedAddress);
    }

    function _storeImplementationToVariables(
        string memory implementationName,
        address implementation
    ) internal {
        // If implementationDeployments is set, the name was already added to the array
        if (implementationDeployments[implementationName] == address(0)) {
            implementationNames.push(implementationName);
        }
        implementationDeployments[implementationName] = implementation;
    }
}
