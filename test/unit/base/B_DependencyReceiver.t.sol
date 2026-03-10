// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

// External Libraries
import {Clones} from "@oz/proxy/Clones.sol";

// Internal Dependencies
import {
    ModuleTest,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@unitTest/core-protocol/CP_ModuleTest.sol";

// SuT
import {
    B_IDependencyReceiver
} from "@base/interfaces/B_IDependencyReceiver.sol";
import {
    B_DependencyReceiverMock
} from "@mocks/base/B_DependencyReceiverMock.sol";
import {L_DependencyReceiver} from "@lib/L_DependencyReceiver.sol";

// Errors
import {OZErrors} from "@testUtilities/OZErrors.sol";
import {IERC165} from "forge-std/interfaces/IERC165.sol";

/* Test B_DependencyReceiver functions
    ├── Given getDependencyInterfaceIds() is called
    │   ├── And no dependencies are set
    │   │   └── When the function is called
    │   │       └── Then it should return empty array
    │   └── And dependencies are set
    │       └── When the function is called
    │           └── Then it should return the interface IDs
    ├── Given findAllDependencies() is called
    │   ├── And orchestrator has matching modules
    │   │   └── When the function is called
    │   │       └── Then it should return module addresses
    │   └── And orchestrator has no matching modules
    │       └── When the function is called
    │           └── Then it should return zero addresses
    ├── Given supplyDependencies() is called
    │   ├── And dependencies are not yet supplied
    │   │   └── When the function is called
    │   │       └── Then it should store dependencies
    │   └── And dependencies are already supplied
    │       └── When the function is called
    │           └── Then it should revert
*/

contract B_DependencyReceiverTest is ModuleTest {
    // SuT
    B_DependencyReceiverMock dependencyReceiver;

    // Test parameters
    bytes4 constant INTERFACE_ID_1 = bytes4(0x12345678);
    bytes4 constant INTERFACE_ID_2 = bytes4(0x87654321);

    function setUp() public {
        // Deploy SuT
        address impl = address(new B_DependencyReceiverMock());
        dependencyReceiver = B_DependencyReceiverMock(Clones.clone(impl));

        _setUpOrchestrator(dependencyReceiver);

        // Init Module
        dependencyReceiver.init(_orchestrator, _METADATA, abi.encode());
    }

    //--------------------------------------------------------------------------
    // Tests: Interface Support

    function testSupportsInterface() public {
        assertTrue(
            dependencyReceiver.supportsInterface(
                type(B_IDependencyReceiver).interfaceId
            )
        );
        assertTrue(
            dependencyReceiver.supportsInterface(type(CP_IModule).interfaceId)
        );
    }

    //--------------------------------------------------------------------------
    // Tests: Initialization

    function testInit() public override(ModuleTest) {
        assertEq(
            address(dependencyReceiver.orchestrator()), address(_orchestrator)
        );
    }

    function testReinitFails() public override(ModuleTest) {
        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        dependencyReceiver.init(_orchestrator, _METADATA, abi.encode());
    }

    //--------------------------------------------------------------------------
    // Tests: getDependencyInterfaceIds

    function testGetDependencyInterfaceIds_Empty() public {
        bytes4[] memory interfaceIds =
            dependencyReceiver.getDependencyInterfaceIds();
        assertEq(interfaceIds.length, 0);
    }

    function testGetDependencyInterfaceIds_WithDependencies() public {
        bytes4[] memory testIds = new bytes4[](2);
        testIds[0] = INTERFACE_ID_1;
        testIds[1] = INTERFACE_ID_2;

        dependencyReceiver.setDependencyInterfaceIds(testIds);

        // Now getDependencyInterfaceIds() should return the configured IDs
        bytes4[] memory interfaceIds =
            dependencyReceiver.getDependencyInterfaceIds();
        assertEq(interfaceIds.length, 2);
        assertEq(interfaceIds[0], INTERFACE_ID_1);
        assertEq(interfaceIds[1], INTERFACE_ID_2);
    }

    function testGetDependencyInterfaceIds_MultipleCalls() public {
        bytes4[] memory testIds = new bytes4[](1);
        testIds[0] = INTERFACE_ID_1;

        dependencyReceiver.setDependencyInterfaceIds(testIds);

        bytes4[] memory interfaceIds1 =
            dependencyReceiver.getDependencyInterfaceIds();
        bytes4[] memory interfaceIds2 =
            dependencyReceiver.getDependencyInterfaceIds();

        assertEq(interfaceIds1.length, interfaceIds2.length);
        assertEq(interfaceIds1[0], interfaceIds2[0]);
    }

    //--------------------------------------------------------------------------
    // Tests: findAllDependencies

    function testFindAllDependencies_NoMatchingModules() public {
        bytes4[] memory testIds = new bytes4[](1);
        testIds[0] = INTERFACE_ID_1;
        dependencyReceiver.setDependencyInterfaceIds(testIds);

        address[] memory dependencies = L_DependencyReceiver.findAllDependencies(
            dependencyReceiver, _orchestrator
        );

        assertEq(dependencies.length, 1);
        assertEq(dependencies[0], address(0)); // No matching module
    }

    function testFindAllDependencies_WithMatchingModule() public {
        // Create a mock that supports the interface
        MockERC165 mock = new MockERC165(INTERFACE_ID_1);
        _orchestrator.addModuleForTesting(address(mock));

        bytes4[] memory testIds = new bytes4[](1);
        testIds[0] = INTERFACE_ID_1;
        dependencyReceiver.setDependencyInterfaceIds(testIds);

        address[] memory dependencies = L_DependencyReceiver.findAllDependencies(
            dependencyReceiver, _orchestrator
        );

        assertEq(dependencies.length, 1);
        assertEq(dependencies[0], address(mock));
    }

    function testFindAllDependencies_MultipleInterfaces() public {
        bytes4[] memory testIds = new bytes4[](2);
        testIds[0] = INTERFACE_ID_1;
        testIds[1] = INTERFACE_ID_2;
        dependencyReceiver.setDependencyInterfaceIds(testIds);

        MockERC165 mock1 = new MockERC165(INTERFACE_ID_1);
        MockERC165 mock2 = new MockERC165(INTERFACE_ID_2);

        _orchestrator.addModuleForTesting(address(mock1));
        _orchestrator.addModuleForTesting(address(mock2));

        address[] memory dependencies = L_DependencyReceiver.findAllDependencies(
            dependencyReceiver, _orchestrator
        );

        assertEq(dependencies.length, 2);
        assertEq(dependencies[0], address(mock1));
        assertEq(dependencies[1], address(mock2));
    }

    function testFindAllDependencies_ModuleDoesNotSupportInterface() public {
        // Add a module that doesn't support ERC165 (will revert on supportsInterface call)
        // We need to create a contract that doesn't implement IERC165 properly
        address nonERC165Module = address(new NonERC165Contract());
        _orchestrator.addModuleForTesting(nonERC165Module);

        bytes4[] memory testIds = new bytes4[](1);
        testIds[0] = INTERFACE_ID_1;
        dependencyReceiver.setDependencyInterfaceIds(testIds);

        // The function should catch the revert and continue to next module
        address[] memory dependencies = L_DependencyReceiver.findAllDependencies(
            dependencyReceiver, _orchestrator
        );

        assertEq(dependencies.length, 1);
        assertEq(dependencies[0], address(0)); // No matching module
    }

    //--------------------------------------------------------------------------
    // Tests: supplyDependencies

    function testSupplyDependencies_Success() public {
        address[] memory dependencies = new address[](2);
        dependencies[0] = makeAddr("dep1");
        dependencies[1] = makeAddr("dep2");

        dependencyReceiver.supplyDependencies(dependencies);

        address[] memory supplied = dependencyReceiver.getSuppliedDependencies();
        assertEq(supplied.length, 2);
        assertEq(supplied[0], dependencies[0]);
        assertEq(supplied[1], dependencies[1]);
    }

    function testSupplyDependencies_EmptyArray() public {
        address[] memory dependencies = new address[](0);

        dependencyReceiver.supplyDependencies(dependencies);

        address[] memory supplied = dependencyReceiver.getSuppliedDependencies();
        assertEq(supplied.length, 0);
    }

    function testSupplyDependencies_AlreadySupplied() public {
        address[] memory dependencies1 = new address[](1);
        dependencies1[0] = makeAddr("dep1");

        dependencyReceiver.supplyDependencies(dependencies1);

        address[] memory dependencies2 = new address[](1);
        dependencies2[0] = makeAddr("dep2");

        vm.expectRevert(
            B_IDependencyReceiver.B_IDependencyReceiver__DependenciesAlreadySupplied
                .selector
        );
        dependencyReceiver.supplyDependencies(dependencies2);
    }

    function testSupplyDependencies_ZeroAddress() public {
        address[] memory dependencies = new address[](1);
        dependencies[0] = address(0);

        dependencyReceiver.supplyDependencies(dependencies);

        address[] memory supplied = dependencyReceiver.getSuppliedDependencies();
        assertEq(supplied.length, 1);
        assertEq(supplied[0], address(0));
    }

    function testSupplyDependencies_ReadIndex() public {
        address[] memory dependencies = new address[](3);
        dependencies[0] = makeAddr("dep1");
        dependencies[1] = makeAddr("dep2");
        dependencies[2] = makeAddr("dep3");

        dependencyReceiver.supplyDependencies(dependencies);

        uint8 readIndex = dependencyReceiver.getReadIndex();
        assertEq(readIndex, 3);
    }

    //--------------------------------------------------------------------------
    // Tests: Edge Cases

    function testGetDependencyInterfaceIds_LargeArray() public {
        bytes4[] memory testIds = new bytes4[](10);
        for (uint i = 0; i < 10; i++) {
            testIds[i] = bytes4(uint32(i + 1));
        }

        dependencyReceiver.setDependencyInterfaceIds(testIds);

        bytes4[] memory interfaceIds =
            dependencyReceiver.getDependencyInterfaceIds();
        assertEq(interfaceIds.length, 10);
    }

    function testFindAllDependencies_FirstModuleMatches() public {
        // Add multiple modules, first one matches
        MockERC165 mock1 = new MockERC165(INTERFACE_ID_1);
        MockERC165 mock2 = new MockERC165(INTERFACE_ID_1);

        _orchestrator.addModuleForTesting(address(mock1));
        _orchestrator.addModuleForTesting(address(mock2));

        bytes4[] memory testIds = new bytes4[](1);
        testIds[0] = INTERFACE_ID_1;
        dependencyReceiver.setDependencyInterfaceIds(testIds);

        address[] memory dependencies = L_DependencyReceiver.findAllDependencies(
            dependencyReceiver, _orchestrator
        );

        assertEq(dependencies.length, 1);
        // Should return first matching module
        assertEq(dependencies[0], address(mock1));
    }

    function testSupplyDependencies_MultipleCallsAfterFirst() public {
        address[] memory dependencies1 = new address[](1);
        dependencies1[0] = makeAddr("dep1");

        dependencyReceiver.supplyDependencies(dependencies1);

        // Try to supply again - should revert
        address[] memory dependencies2 = new address[](1);
        dependencies2[0] = makeAddr("dep2");

        vm.expectRevert(
            B_IDependencyReceiver.B_IDependencyReceiver__DependenciesAlreadySupplied
                .selector
        );
        dependencyReceiver.supplyDependencies(dependencies2);
    }

    //--------------------------------------------------------------------------
    // Tests: Fuzz Tests

    function testGetDependencyInterfaceIdsFuzz(bytes4[] memory interfaceIds)
        public
    {
        vm.assume(interfaceIds.length <= 100); // Reasonable limit

        dependencyReceiver.setDependencyInterfaceIds(interfaceIds);

        bytes4[] memory result = dependencyReceiver.getDependencyInterfaceIds();
        assertEq(result.length, interfaceIds.length);

        for (uint i = 0; i < interfaceIds.length; i++) {
            assertEq(result[i], interfaceIds[i]);
        }
    }

    function testSupplyDependenciesFuzz(address[] memory dependencies) public {
        vm.assume(dependencies.length <= 100); // Reasonable limit

        dependencyReceiver.supplyDependencies(dependencies);

        address[] memory supplied = dependencyReceiver.getSuppliedDependencies();
        assertEq(supplied.length, dependencies.length);

        for (uint i = 0; i < dependencies.length; i++) {
            assertEq(supplied[i], dependencies[i]);
        }
    }
}

// Helper contract for testing ERC165 support
contract MockERC165 is IERC165 {
    bytes4 private _interfaceId;

    constructor(bytes4 interfaceId) {
        _interfaceId = interfaceId;
    }

    function supportsInterface(bytes4 interfaceId)
        external
        view
        override
        returns (bool)
    {
        return interfaceId == _interfaceId
            || interfaceId == type(IERC165).interfaceId;
    }
}

// Helper contract that doesn't support ERC165 (will revert on supportsInterface)
contract NonERC165Contract {
    // This contract doesn't implement IERC165, so calling supportsInterface will revert
    // This is used to test the error handling in _findModuleByInterface

    }
