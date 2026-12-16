classdef KgpullTest < matlab.unittest.TestCase
% KgpullTest - Unit tests for the kgpull function
%
% This test class covers:
% - Basic metadata retrieval with valid identifiers
% - Identifier validation (UUID format, KG prefix handling)
% - Link resolution functionality at different depths
% - Error handling for invalid identifiers and network issues
% - Integration with KGIntancesAPIMockClient
% - Edge cases (empty responses, client errors)

    properties (TestParameter)
        % Test with different valid UUID formats
        validUUIDs = {
            "550e8400-e29b-41d4-a716-446655440000", ...
            "6ba7b810-9dad-11d1-80b4-00c04fd430c8", ...
            "6ba7b811-9dad-11d1-80b4-00c04fd430c8"
        }

        % Test with different link resolution depths
        linkDepths = {0, 1, 2, 5}
    end

    properties
        MockClient
        TestIdentifier
        MockKgNode
        MockLinkedNodes
    end

    methods (TestClassSetup)
        function setupEnvironment(testCase)
            testCase.applyFixture(omkg.test.fixtures.KgOpenMindsVersionFixture());
        end
    end

    methods (TestMethodSetup)
        function setupTest(testCase)
            % Create mock client (for KG instances api) and test data
            testCase.MockClient = omkg.test.helper.mock.KGIntancesAPIMockClient();
            testCase.TestIdentifier = "550e8400-e29b-41d4-a716-446655440000";

            % Create mock KG node data
            testCase.MockKgNode = testCase.createMockKgNode();
            testCase.MockLinkedNodes = testCase.createMockLinkedNodes();

            % Set up mock client responses
            testCase.MockClient.setInstanceResponse(testCase.MockKgNode);
            testCase.MockClient.setBulkResponse(testCase.MockLinkedNodes);
        end
    end

    methods (Test)

        function testRequestedOrderIsKeptAcrossTypes(testCase)
            % The requested instances are returned in the order they were
            % asked for, also when their types alternate.
            identifiers = "d1b2c3d4-0000-4000-8000-00000000000" + ["1", "2", "3"];
            types = ["Person", "Organization", "Person"];
            nameProperties = ["givenName", "fullName", "givenName"];
            nodes = cell(1, 3);
            for i = 1:3
                nodes{i} = struct('x_id', omkg.internal.constants.KgInstanceIRIPrefix + "/" + identifiers(i), ...
                    'x_type', {{char("https://openminds.om-i.org/types/" + types(i))}});
                nodes{i}.("https___openminds_om_i_org_props_" + nameProperties(i)) = 'Name';
            end
            testCase.MockClient.setBulkResponse(nodes);

            result = kgpull(identifiers, 'Client', testCase.MockClient);

            testCase.verifyEqual(cellfun(@class, result, 'UniformOutput', false), ...
                {'openminds.core.actors.Person', 'openminds.core.actors.Organization', ...
                'openminds.core.actors.Person'})
            testCase.verifyEqual(cellfun(@(instance) string(instance.id), result), ...
                omkg.internal.constants.KgInstanceIRIPrefix + "/" + identifiers)
        end

        function testBasicPull(testCase)
            % Test basic metadata retrieval with valid identifier

            result = kgpull(testCase.TestIdentifier, 'Client', testCase.MockClient);

            testCase.verifyNotEmpty(result, 'Should return non-empty result');
            testCase.verifyInstanceOf(result, 'openminds.Node', ...
                'Should return openMINDS schema instance');
            testCase.verifyClass(result, 'openminds.core.Person', ...
                'Should return openMINDS schema instance');

            % Verify client was called correctly
            testCase.verifyTrue(testCase.MockClient.wasCalledWith('getInstancesBulk', 1, testCase.TestIdentifier), ...
                'Client should have been called with correct identifier');
        end

        function testPullWithKgPrefix(testCase)
            % Test with KG-prefixed identifier
            kgPrefix = omkg.internal.constants.KgInstanceIRIPrefix;
            prefixedId = kgPrefix + "/" + testCase.TestIdentifier;

            result = kgpull(prefixedId, 'Client', testCase.MockClient);

            testCase.verifyNotEmpty(result, 'Should handle KG-prefixed identifiers');

            % Verify the UUID was extracted correctly for the API call
            testCase.verifyTrue(testCase.MockClient.wasCalledWith('getInstancesBulk', 1, testCase.TestIdentifier), ...
                'Client should extract UUID from prefixed identifier');
        end

        function testInvalidIdentifier(testCase)
            % Test error handling for invalid identifiers
            invalidIds = ["not-a-uuid", "123", "", "invalid-format-here"];

            for i = 1:length(invalidIds)
                testCase.verifyError(...
                    @() kgpull(invalidIds(i), 'Client', testCase.MockClient), ...
                    "OMKG:validator:InvalidUUID", ...
                    sprintf('Should reject invalid identifier: %s', invalidIds(i)));
            end
        end

        function testValidUUIDs(testCase, validUUIDs)
            % Test that various valid UUID formats are accepted

            testCase.verifyWarningFree(...
                @() kgpull(validUUIDs, 'Client', testCase.MockClient), ...
                sprintf('Should accept valid UUID: %s', validUUIDs));
        end

        function testLinkResolution(testCase, linkDepths)
            % Test link resolution at different depths

            result = kgpull(testCase.TestIdentifier, ...
                'NumLinksToResolve', linkDepths, ...
                'Client', testCase.MockClient);

            testCase.verifyNotEmpty(result, ...
                sprintf('Should resolve links at depth %d', linkDepths));

            % The requested node is read first, through the bulk endpoint
            calls = testCase.MockClient.getCallsFor('getInstancesBulk');
            testCase.verifyEqual(calls(1).args{1}, testCase.TestIdentifier)
            testCase.verifyTrue(calls(1).options.RawOutput, ...
                sprintf('Should read the requested node as raw text for depth %d', linkDepths));
        end

        function testServerOption(testCase)
            % Test server selection option

            result = kgpull(testCase.TestIdentifier, ...
                'Server', ebrains.kg.enum.KGServer.PREPROD, ...
                'Client', testCase.MockClient);

            testCase.verifyNotEmpty(result, 'Should accept server option');
        end

        function testStageDefaultsToInProgressThenReleased(testCase)
            % The draft is preferred, so a pulled instance holds the edits
            % made since its release; an instance without a draft is read
            % in its released version.

            kgpull(testCase.TestIdentifier, 'Client', testCase.MockClient);

            calls = testCase.MockClient.getCallsFor('getInstancesBulk');
            testCase.verifyEqual(calls(1).args{2}, ebrains.kg.enum.KGStage.IN_PROGRESS, ...
                'The instance should be looked up in IN_PROGRESS first by default');
            testCase.verifyNumElements(calls, 1, ...
                'An instance found in IN_PROGRESS should not be looked up again');
        end

        function testOneInstanceWithoutDraftIsReadReleased(testCase)
            % A user without read rights on the draft gets no entry from
            % the bulk endpoint in IN_PROGRESS, and the released version
            % from the next request.
            testCase.MockClient.MissingInStages = ebrains.kg.enum.KGStage.IN_PROGRESS;

            person = kgpull(testCase.TestIdentifier, 'Client', testCase.MockClient);

            testCase.verifyClass(person, 'openminds.core.Person')
            calls = testCase.MockClient.getCallsFor('getInstancesBulk');
            testCase.verifyEqual([calls(1:2).args], {testCase.TestIdentifier, ...
                ebrains.kg.enum.KGStage.IN_PROGRESS, testCase.TestIdentifier, ...
                ebrains.kg.enum.KGStage.RELEASED})
            testCase.verifyEqual(testCase.MockClient.getCallCount('getInstance'), 0, ...
                'GET /instances/{id} refuses a user without curator rights in every stage')
        end

        function testStageOptionIsForwarded(testCase)
            % The stage reaches the client as given, so a caller can read
            % released versions only.

            kgpull(testCase.TestIdentifier, 'Stage', "RELEASED", 'Client', testCase.MockClient);

            calls = testCase.MockClient.getCallsFor('getInstancesBulk');
            testCase.verifyEqual(calls(1).args{2}, ebrains.kg.enum.KGStage.RELEASED, ...
                'The Stage option should reach the client unchanged');
        end

        function testEmptyResponse(testCase)
            % Test handling of empty response from KG

            testCase.MockClient.setInstanceResponse([]);

            testCase.verifyError(...
                @() kgpull(testCase.TestIdentifier, 'Client', testCase.MockClient), ...
                'OMKG:kgpull:NothingRead', ...
                'An instance that no stage holds should raise NothingRead');
        end

        function testClientError(testCase)
            % Test handling of client errors

            testException = MException('MATLAB:test:MockError', 'Network error');
            testCase.MockClient.setError('getInstancesBulk', testException);

            testCase.verifyError(...
                @() kgpull(testCase.TestIdentifier, 'Client', testCase.MockClient), ...
                'MATLAB:test:MockError', ...
                'Should propagate client errors');
        end
    end

    methods (Static)

        function mockNode = createMockKgNode()
            % Create mock KG node data structure
            mockNode = struct();
            mockNode.x_id = "550e8400-e29b-41d4-a716-446655440000";
            mockNode.x_type = "https://openminds.ebrains.eu/core/Person";
            mockNode.givenName = "John";
            mockNode.familyName = "Doe";

            % An embedded affiliation that links to an organization
            mockNode.affiliation = struct();
            mockNode.affiliation.x_type = "https://openminds.ebrains.eu/core/Affiliation";
            mockNode.affiliation.memberOf = struct();
            mockNode.affiliation.memberOf.x_id = "https://kg.ebrains.eu/api/instances/660e8400-e29b-41d4-a716-446655440001";
        end

        function mockNodes = createMockLinkedNodes()
            % Create mock linked node data
            mockNodes = cell(1, 2);

            % First linked node (affiliation)
            mockNodes{1} = struct();
            mockNodes{1}.x_id = "https://kg.ebrains.eu/api/instances/660e8400-e29b-41d4-a716-446655440001";
            mockNodes{1}.x_type = "https://openminds.ebrains.eu/core/Organization";
            mockNodes{1}.shortName = "Test University";

            % Second linked node
            mockNodes{2} = struct();
            mockNodes{2}.x_id = "https://kg.ebrains.eu/api/instances/770e8400-e29b-41d4-a716-446655440002";
            mockNodes{2}.x_type = "https://openminds.ebrains.eu/core/Dataset";
            mockNodes{2}.shortName = "Test Dataset";
        end
    end
end
