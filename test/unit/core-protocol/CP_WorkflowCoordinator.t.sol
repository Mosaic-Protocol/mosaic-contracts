// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

// External Libraries
import {Clones} from "@oz/proxy/Clones.sol";

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// Internal Dependencies
import {CP_WorkflowCoordinator} from "@cp/CP_WorkflowCoordinator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";

// Internal Interfaces
import {
    CP_IWorkflowCoordinator,
    AG_IAuthorizer,
    PR_IPaymentProcessor
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

import {CP_TransactionRelay} from "@cp/CP_TransactionRelay.sol";

// Mocks
import {
    VM_VaultManagerMock,
    VM_IVaultManager
} from "@mocks/vault-management/VM_VaultManagerMock.sol";
import {
    AG_AuthorizerMock
} from "@mocks/access-and-governance/AG_AuthorizerMock.sol";
import {
    PR_PaymentProcessorMock
} from "@mocks/payments-and-rewards/PR_PaymentProcessorMock.sol";
import {
    CP_ProtocolAdminMock
} from "@mocks/core-protocol/CP_ProtocolAdminMock.sol";
import {
    CP_ModuleFactoryMock
} from "@mocks/core-protocol/CP_ModuleFactoryMock.sol";
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";

import {CP_ModuleMock} from "@mocks/core-protocol/CP_ModuleMock.sol";
// Errors
import {OZErrors} from "@testUtilities/OZErrors.sol";

// Helper
import {TypeSanityHelper} from "@testUtilities/TypeSanityHelper.sol";

contract CP_WorkflowCoordinatorTest is Test {
    // SuT
    CP_WorkflowCoordinator orchestrator;

    // Helper
    TypeSanityHelper types;

    // Mocks
    VM_VaultManagerMock fundingManager;
    AG_AuthorizerMock authorizer;
    PR_PaymentProcessorMock paymentProcessor;
    CP_ProtocolAdminMock governor;
    CP_ModuleFactoryMock moduleFactory;
    ERC20Mock token;
    CP_TransactionRelay forwarder;

    event AuthorizerUpdated(address indexed _address);
    event FundingManagerUpdated(address indexed _address);
    event PaymentProcessorUpdated(address indexed _address);
    event OrchestratorInitialized(
        uint indexed orchestratorId_,
        address fundingManager,
        address authorizer,
        address paymentProcessor,
        address[] modules,
        address governor
    );

    function setUp() public {
        fundingManager = new VM_VaultManagerMock();
        authorizer = new AG_AuthorizerMock();
        paymentProcessor = new PR_PaymentProcessorMock();
        governor = new CP_ProtocolAdminMock();
        moduleFactory = new CP_ModuleFactoryMock();
        forwarder = new CP_TransactionRelay();
        token = new ERC20Mock("TestToken", "TST", 18);

        address impl = address(new CP_WorkflowCoordinator(address(forwarder)));
        orchestrator = CP_WorkflowCoordinator(Clones.clone(impl));

        types = new TypeSanityHelper(address(orchestrator));
    }

    //--------------------------------------------------------------------------
    // Tests: Initialization

    function testInit(uint orchestratorId, uint moduleAmount) public {
        types.assumeValidOrchestratorId(orchestratorId);

        address[] memory modules = createModules(moduleAmount);

        address wrongModule = address(new CP_ModuleMock());

        // We expect reverts when trying to set the wrong module as any of the privileged modules
        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IWorkflowCoordinator.Orchestrator__InvalidModuleType
                .selector,
                wrongModule
            )
        );
        orchestrator.init(
            orchestratorId,
            address(moduleFactory),
            modules,
            VM_IVaultManager(wrongModule),
            authorizer,
            paymentProcessor,
            governor
        );

        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IWorkflowCoordinator.Orchestrator__InvalidModuleType
                .selector,
                wrongModule
            )
        );
        orchestrator.init(
            orchestratorId,
            address(moduleFactory),
            modules,
            fundingManager,
            AG_IAuthorizer(wrongModule),
            paymentProcessor,
            governor
        );

        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IWorkflowCoordinator.Orchestrator__InvalidModuleType
                .selector,
                wrongModule
            )
        );
        orchestrator.init(
            orchestratorId,
            address(moduleFactory),
            modules,
            fundingManager,
            authorizer,
            PR_IPaymentProcessor(wrongModule),
            governor
        );

        // Now we test correct initialization
        vm.expectEmit(true, true, true, false);
        emit OrchestratorInitialized(
            orchestratorId,
            address(fundingManager),
            address(authorizer),
            address(paymentProcessor),
            modules,
            address(governor)
        );

        // Initialize orchestrator.
        orchestrator.init(
            orchestratorId,
            address(moduleFactory),
            modules,
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );

        // Check that orchestrator's storage correctly initialized.
        assertEq(orchestrator.orchestratorId(), orchestratorId);
        assertEq(address(orchestrator.authorizer()), address(authorizer));
        assertEq(
            address(orchestrator.paymentProcessor()), address(paymentProcessor)
        );

        assertEq(
            address(orchestrator.fundingManager()), address(fundingManager)
        );
        assertTrue(orchestrator.isTrustedForwarder(address(forwarder)));
    }

    function testReinitFails(uint orchestratorId, uint moduleAmount) public {
        address[] memory modules = createModules(moduleAmount);

        // Initialize orchestrator.
        orchestrator.init(
            orchestratorId,
            address(moduleFactory),
            modules,
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );

        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        orchestrator.init(
            orchestratorId,
            address(moduleFactory),
            modules,
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );
    }

    //--------------------------------------------------------------------------
    // Tests: Replacing the three base modules: authorizer, funding manager,
    //        payment processor

    function testInitiateAndExecuteSetAuthorizer(
        uint orchestratorId,
        uint moduleAmount
    ) public {
        types.assumeValidOrchestratorId(orchestratorId);

        // Initialize orchestrator.
        orchestrator.init(
            orchestratorId,
            address(moduleFactory),
            createModules(moduleAmount),
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );

        authorizer.setIsAuthorized(address(this), true);

        // Create new authorizer module
        AG_AuthorizerMock newAuthorizer = new AG_AuthorizerMock();

        newAuthorizer.mockInit(abi.encode(address(0xA11CE)));

        orchestrator.initiateSetAuthorizerWithTimelock(newAuthorizer);
        vm.warp(block.timestamp + orchestrator.MODULE_UPDATE_TIMELOCK());

        // set the new authorizer module
        vm.expectEmit(true, true, true, true);
        emit AuthorizerUpdated(address(newAuthorizer));
        orchestrator.executeSetAuthorizer(newAuthorizer);

        assertTrue(orchestrator.authorizer() == newAuthorizer);

        // verify whether the init value is set and not the value from the old
        // authorizer, to check whether the replacement is successful
        bytes32 adminRole = orchestrator.authorizer().getAdminRole();
        assertFalse(orchestrator.authorizer().hasRole(adminRole, address(this)));
        assertTrue(
            orchestrator.authorizer().hasRole(adminRole, address(0xA11CE))
        );
    }

    /// forge-config: default.allow_internal_expect_revert = true
    function testExecuteSetAuthorizer_FailsIfWrongModuleType(
        uint orchestratorId,
        uint moduleAmount
    ) public {
        types.assumeValidOrchestratorId(orchestratorId);

        // Initialize orchestrator.
        orchestrator.init(
            orchestratorId,
            address(moduleFactory),
            createModules(moduleAmount),
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );

        authorizer.setIsAuthorized(address(this), true);

        // Create new authorizer module
        address newAuthorizer = address(0x8888);

        // set the new payment processor module. First the verification function reverts, then the setter.
        vm.expectRevert();
        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IWorkflowCoordinator.Orchestrator__InvalidModuleType
                .selector,
                newAuthorizer
            )
        );
        orchestrator.executeSetAuthorizer(AG_IAuthorizer(newAuthorizer));
        assertTrue(orchestrator.authorizer() == authorizer);
    }

    /// forge-config: default.allow_internal_expect_revert = true
    function testInitiateSetAuthorizerWithTimelock_FailsIfWrongModuleType(
        uint orchestratorId,
        uint moduleAmount
    ) public {
        types.assumeValidOrchestratorId(orchestratorId);

        // Initialize orchestrator.
        orchestrator.init(
            orchestratorId,
            address(moduleFactory),
            createModules(moduleAmount),
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );

        authorizer.setIsAuthorized(address(this), true);

        // Create new authorizer module
        address newAuthorizer = address(0x8888);

        // set the new payment processor module. First the verification function reverts, then the setter.
        vm.expectRevert();
        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IWorkflowCoordinator.Orchestrator__InvalidModuleType
                .selector,
                newAuthorizer
            )
        );
        orchestrator.initiateSetAuthorizerWithTimelock(
            AG_IAuthorizer(newAuthorizer)
        );
        assertTrue(orchestrator.authorizer() == authorizer);
    }

    function testInitiateAndExecuteSetFundingManager(
        uint orchestratorId,
        uint moduleAmount
    ) public {
        types.assumeValidOrchestratorId(orchestratorId);

        // Initialize orchestrator.
        orchestrator.init(
            orchestratorId,
            address(moduleFactory),
            createModules(moduleAmount),
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );

        authorizer.setIsAuthorized(address(this), true);
        VM_VaultManagerMock(address(orchestrator.fundingManager()))
            .setToken(IERC20(address(0xA11CE)));

        // Create new funding manager module
        VM_VaultManagerMock newFundingManager = new VM_VaultManagerMock();
        newFundingManager.setToken(IERC20(address(0xA11CE)));

        orchestrator.initiateSetFundingManagerWithTimelock(newFundingManager);
        vm.warp(block.timestamp + orchestrator.MODULE_UPDATE_TIMELOCK());

        // set the new funding manager module
        vm.expectEmit(true, true, true, true);
        emit FundingManagerUpdated(address(newFundingManager));
        orchestrator.executeSetFundingManager(newFundingManager);
        assertTrue(orchestrator.fundingManager() == newFundingManager);
        assertTrue(
            address((orchestrator.fundingManager()).token()) == address(0xA11CE)
        );
    }

    /// forge-config: default.allow_internal_expect_revert = true
    function testInitiateSetFundingManagerWithTimelock_FailsIfWrongModuleType(
        uint orchestratorId,
        uint moduleAmount
    ) public {
        types.assumeValidOrchestratorId(orchestratorId);
        // Initialize orchestrator.
        orchestrator.init(
            orchestratorId,
            address(moduleFactory),
            createModules(moduleAmount),
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );

        authorizer.setIsAuthorized(address(this), true);
        VM_VaultManagerMock(address(orchestrator.fundingManager()))
            .setToken(IERC20(address(0xA11CE)));

        // Create new funding manager module
        address newFundingManager = address(0x8888);

        vm.expectRevert();
        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IWorkflowCoordinator.Orchestrator__InvalidModuleType
                .selector,
                newFundingManager
            )
        );
        orchestrator.initiateSetFundingManagerWithTimelock(
            VM_IVaultManager(newFundingManager)
        );
        assertTrue(orchestrator.fundingManager() == fundingManager);
    }

    /// forge-config: default.allow_internal_expect_revert = true
    function testExecuteSetFundingManager_FailsIfWrongModuleType(
        uint orchestratorId,
        uint moduleAmount
    ) public {
        types.assumeValidOrchestratorId(orchestratorId);
        // Initialize orchestrator.
        orchestrator.init(
            orchestratorId,
            address(moduleFactory),
            createModules(moduleAmount),
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );

        authorizer.setIsAuthorized(address(this), true);
        VM_VaultManagerMock(address(orchestrator.fundingManager()))
            .setToken(IERC20(address(0xA11CE)));

        // Create new funding manager module
        address newFundingManager = address(0x8888);

        vm.expectRevert();
        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IWorkflowCoordinator.Orchestrator__InvalidModuleType
                .selector,
                newFundingManager
            )
        );
        orchestrator.executeSetFundingManager(
            VM_IVaultManager(newFundingManager)
        );
        assertTrue(orchestrator.fundingManager() == fundingManager);
    }

    function testInitiateAndExecuteSetFundingManager_failsIfMismatchedTokens(
        uint orchestratorId,
        uint moduleAmount
    ) public {
        types.assumeValidOrchestratorId(orchestratorId);
        // Initialize orchestrator.
        orchestrator.init(
            orchestratorId,
            address(moduleFactory),
            createModules(moduleAmount),
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );

        authorizer.setIsAuthorized(address(this), true);
        VM_VaultManagerMock(address(orchestrator.fundingManager()))
            .setToken(IERC20(address(0xA11CE)));

        // Create new funding manager module
        VM_VaultManagerMock newFundingManager = new VM_VaultManagerMock();
        newFundingManager.setToken(IERC20(address(0xB0B)));

        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IWorkflowCoordinator.Orchestrator__MismatchedTokenForFundingManager
                    .selector,
                orchestrator.fundingManager().token(),
                newFundingManager.token()
            )
        );
        orchestrator.initiateSetFundingManagerWithTimelock(newFundingManager);
    }

    function testInitiateAndExecuteSetPaymentProcessor(
        uint orchestratorId,
        uint moduleAmount
    ) public {
        types.assumeValidOrchestratorId(orchestratorId);
        // Initialize orchestrator.
        orchestrator.init(
            orchestratorId,
            address(moduleFactory),
            createModules(moduleAmount),
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );

        authorizer.setIsAuthorized(address(this), true);

        // Create new payment processor module
        PR_PaymentProcessorMock newPaymentProcessor =
            new PR_PaymentProcessorMock();

        orchestrator.initiateSetPaymentProcessorWithTimelock(
            newPaymentProcessor
        );
        vm.warp(block.timestamp + orchestrator.MODULE_UPDATE_TIMELOCK());

        // set the new payment processor module
        vm.expectEmit(true, true, true, true);
        emit PaymentProcessorUpdated(address(newPaymentProcessor));
        orchestrator.executeSetPaymentProcessor(newPaymentProcessor);
        assertTrue(orchestrator.paymentProcessor() == newPaymentProcessor);
    }

    /// forge-config: default.allow_internal_expect_revert = true
    function testInitiateSetPaymentProcessorWithTimelock_FailsIfWrongModuleType(
        uint orchestratorId,
        uint moduleAmount
    ) public {
        types.assumeValidOrchestratorId(orchestratorId);
        // Initialize orchestrator.
        orchestrator.init(
            orchestratorId,
            address(moduleFactory),
            createModules(moduleAmount),
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );

        authorizer.setIsAuthorized(address(this), true);

        // Create new payment processor module
        address newPaymentProcessor = address(0x8888);

        // set the new payment processor module. First the verification function reverts, then the setter.
        vm.expectRevert();
        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IWorkflowCoordinator.Orchestrator__InvalidModuleType
                .selector,
                newPaymentProcessor
            )
        );
        orchestrator.initiateSetPaymentProcessorWithTimelock(
            PR_IPaymentProcessor(newPaymentProcessor)
        );

        assertTrue(orchestrator.paymentProcessor() == paymentProcessor);
    }

    /// forge-config: default.allow_internal_expect_revert = true
    function testExecuteSetPaymentProcessor_FailsIfWrongModuleType(
        uint orchestratorId,
        uint moduleAmount
    ) public {
        types.assumeValidOrchestratorId(orchestratorId);
        // Initialize orchestrator.
        orchestrator.init(
            orchestratorId,
            address(moduleFactory),
            createModules(moduleAmount),
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );

        authorizer.setIsAuthorized(address(this), true);

        // Create new payment processor module
        address newPaymentProcessor = address(0x8888);

        // set the new payment processor module. First the verification function reverts, then the setter.
        vm.expectRevert();
        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IWorkflowCoordinator.Orchestrator__InvalidModuleType
                .selector,
                newPaymentProcessor
            )
        );
        orchestrator.executeSetPaymentProcessor(
            PR_IPaymentProcessor(newPaymentProcessor)
        );

        assertTrue(orchestrator.paymentProcessor() == paymentProcessor);
    }

    /*  Test function initiateRemoveModuleWithTimelock
        ├── Given the module address to be removed is the current authorizer
        │   └── When the function initiateRemoveModuleWithTimelock() gets called
        │       └── Then the function should revert
        ├── Given the module address to be removed is the current funding manager
        │   └── When the function initiateRemoveModuleWithTimelock() gets called
        │       └── Then the function should revert
        └── Given the module address to be removed is the current payment processor
            └── When the function initiateRemoveModuleWithTimelock() gets called
                └── Then the function should revert
    */

    function testInitiateRemoveModuleWithTimelock_failsGivenModuleAddressIsCurrentAuthorizer()
        public
    {
        orchestrator.init(
            1,
            address(moduleFactory),
            new address[](0),
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );

        authorizer.setIsAuthorized(address(this), true);
        address currentAuthorizer = address(orchestrator.authorizer());

        vm.expectRevert(
            CP_IWorkflowCoordinator.Orchestrator__InvalidRemovalOfAuthorizer
                .selector
        );
        orchestrator.initiateRemoveModuleWithTimelock(currentAuthorizer);
    }

    function testInitiateRemoveModuleWithTimelock_failsGivenModuleAddressIsCurrentFundingManager()
        public
    {
        orchestrator.init(
            1,
            address(moduleFactory),
            new address[](0),
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );
        address currentFundingManager = address(orchestrator.fundingManager());

        vm.expectRevert(
            CP_IWorkflowCoordinator.Orchestrator__InvalidRemovalOfFundingManager
                .selector
        );
        orchestrator.initiateRemoveModuleWithTimelock(currentFundingManager);
    }

    function testInitiateRemoveModuleWithTimelock_failsGivenModuleAddressIsCurrentPaymentProcessor()
        public
    {
        orchestrator.init(
            1,
            address(moduleFactory),
            new address[](0),
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );
        address currentPaymentProcessor =
            address(orchestrator.paymentProcessor());

        vm.expectRevert(
            CP_IWorkflowCoordinator.Orchestrator__InvalidRemovalOfPaymentProcessor
                .selector
        );
        orchestrator.initiateRemoveModuleWithTimelock(currentPaymentProcessor);
    }
    /*  Test function executeRemoveModule
        ├── Given the module address to be removed is the current authorizer
        │   └── When the function executeRemoveModule() gets called
        │       └── Then the function should revert
        ├── Given the module address to be removed is the current funding manager
        │   └── When the function executeRemoveModule() gets called
        │       └── Then the function should revert
        └── Given the module address to be removed is the current payment processor
            └── When the function executeRemoveModule() gets called
                └── Then the function should revert
    */

    function testExecuteRemoveModule_failsGivenModuleAddressIsCurrentAuthorizer()
        public
    {
        orchestrator.init(
            1,
            address(moduleFactory),
            new address[](0),
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );

        authorizer.setIsAuthorized(address(this), true);
        address currentAuthorizer = address(orchestrator.authorizer());

        vm.expectRevert(
            CP_IWorkflowCoordinator.Orchestrator__InvalidRemovalOfAuthorizer
                .selector
        );
        orchestrator.executeRemoveModule(currentAuthorizer);
    }

    function testExecuteRemoveModule_failsGivenModuleAddressIsCurrentFundingManager()
        public
    {
        orchestrator.init(
            1,
            address(moduleFactory),
            new address[](0),
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );
        address currentFundingManager = address(orchestrator.fundingManager());

        vm.expectRevert(
            CP_IWorkflowCoordinator.Orchestrator__InvalidRemovalOfFundingManager
                .selector
        );
        orchestrator.executeRemoveModule(currentFundingManager);
    }

    function testExecuteRemoveModule_failsGivenModuleAddressIsCurrentPaymentProcessor()
        public
    {
        orchestrator.init(
            1,
            address(moduleFactory),
            new address[](0),
            fundingManager,
            authorizer,
            paymentProcessor,
            governor
        );
        address currentPaymentProcessor =
            address(orchestrator.paymentProcessor());

        vm.expectRevert(
            CP_IWorkflowCoordinator.Orchestrator__InvalidRemovalOfPaymentProcessor
                .selector
        );
        orchestrator.executeRemoveModule(currentPaymentProcessor);
    }

    //--------------------------------------------------------------------------
    // Helper Functions

    function createModules(uint amount)
        internal
        returns (address[] memory modules)
    {
        if (amount > 50) {
            amount = 50;
        }

        modules = new address[](amount);
        for (uint i = 0; i < amount; i++) {
            modules[i] = address(new CP_ModuleMock());
        }
    }
}
