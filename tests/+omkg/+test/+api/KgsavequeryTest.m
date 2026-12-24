classdef KgsavequeryTest < matlab.unittest.TestCase
% KgsavequeryTest - Store queries with kgsavequery (mock query and instance clients)

    properties (Constant)
        Query = '{"@context":{"@vocab":"https://core.kg.ebrains.eu/vocab/query/"},"meta":{"name":"datasets"}}'
        StoredUUID = "12345678-1234-5678-9012-123456789012"
    end

    properties
        Client omkg.test.helper.mock.KGQueriesMockClient
        InstanceClient omkg.test.helper.mock.KGIntancesAPIMockClient
    end

    methods (TestMethodSetup)
        function isolate(testCase)
            testCase.applyFixture(omkg.test.fixtures.PreferencesFixture());
            testCase.Client = omkg.test.helper.mock.KGQueriesMockClient();
            % By default nothing is stored under any UUID; the real client
            % answers NotFound.
            testCase.InstanceClient = omkg.test.helper.mock.KGIntancesAPIMockClient();
            testCase.InstanceClient.setError("getInstance", ...
                MException("EBRAINS:KG_API:getInstance:NotFound", "Instance not found."));
        end
    end

    methods (Test)
        function testNewQueryIsStoredInThePrivateSpace(testCase)
            identifier = testCase.save();

            saved = testCase.Client.SavedQueries;
            testCase.verifyNumElements(saved, 1)
            testCase.verifyEqual(saved.Payload, string(testCase.Query))
            testCase.verifyEqual(optionValue(saved.Options, "space"), "myspace")
            testCase.verifyEqual(identifier, ...
                omkg.internal.constants.KgInstanceIRIPrefix + "/" + saved.Identifier)
            testCase.verifyTrue(matches(saved.Identifier, ...
                regexpPattern("^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$")))
        end

        function testEachNewQueryGetsItsOwnIdentifier(testCase)
            first = testCase.save();
            second = testCase.save();

            testCase.verifyNotEqual(first, second)
        end

        function testNewQueryInAGivenSpace(testCase)
            testCase.save(Space="collab-lab");

            testCase.verifyEqual(optionValue(testCase.Client.SavedQueries.Options, "space"), ...
                "collab-lab")
        end

        function testReplacingAQueryDeletesItAndStoresTheNewOneInItsSpace(testCase)
            testCase.Client.addStoredQuery(testCase.StoredUUID, "collab-lab")

            identifier = testCase.save(Identifier=omkg.internal.constants.KgInstanceIRIPrefix ...
                + "/" + testCase.StoredUUID);

            testCase.verifyTrue(testCase.InstanceClient.wasCalledWith( ...
                "deleteInstance", 1, testCase.StoredUUID))
            saved = testCase.Client.SavedQueries;
            testCase.verifyEqual(saved.Identifier, testCase.StoredUUID)
            testCase.verifyEqual(optionValue(saved.Options, "space"), "collab-lab")
            testCase.verifyEqual(identifier, ...
                omkg.internal.constants.KgInstanceIRIPrefix + "/" + testCase.StoredUUID)
        end

        function testReplacingAQueryInItsOwnSpace(testCase)
            testCase.Client.addStoredQuery(testCase.StoredUUID, "myspace")

            testCase.save(Identifier=testCase.StoredUUID, Space="myspace");

            testCase.verifyEqual(optionValue(testCase.Client.SavedQueries.Options, "space"), "myspace")
        end

        function testReplacingAQueryInAnotherSpaceErrors(testCase)
            testCase.Client.addStoredQuery(testCase.StoredUUID, "myspace")

            testCase.verifyError(@() testCase.save(Identifier=testCase.StoredUUID, ...
                Space="collab-lab"), "OMKG:kgsavequery:SpaceMismatch")
            testCase.verifyEqual(testCase.InstanceClient.getCallCount("deleteInstance"), 0)
            testCase.verifyEmpty(testCase.Client.SavedQueries)
        end

        function testIdentifierOfAnotherInstanceErrors(testCase)
            testCase.InstanceClient.clearErrors()
            testCase.InstanceClient.setInstanceResponse(struct("x_id", ...
                omkg.internal.constants.KgInstanceIRIPrefix + "/" + testCase.StoredUUID));

            testCase.verifyError(@() testCase.save(Identifier=testCase.StoredUUID), ...
                "OMKG:kgsavequery:NotAQuery")
            testCase.verifyEqual(testCase.InstanceClient.getCallCount("deleteInstance"), 0)
            testCase.verifyEmpty(testCase.Client.SavedQueries)
        end

        function testUnusedIdentifierStoresANewQueryUnderIt(testCase)
            testCase.save(Identifier=testCase.StoredUUID);

            saved = testCase.Client.SavedQueries;
            testCase.verifyEqual(saved.Identifier, testCase.StoredUUID)
            testCase.verifyEqual(optionValue(saved.Options, "space"), "myspace")
            testCase.verifyEqual(testCase.InstanceClient.getCallCount("deleteInstance"), 0)
        end

        function testFailedStoreRestoresTheOldQuery(testCase)
            testCase.Client.addStoredQuery(testCase.StoredUUID, "collab-lab")
            testCase.Client.setSaveQueryError( ...
                MException("EBRAINS:KG_API:saveQuery:BadGateway", "Bad gateway"), 1);

            try
                testCase.save(Identifier=testCase.StoredUUID);
                testCase.verifyFail("kgsavequery did not error.")
            catch ME
                testCase.verifyEqual(ME.identifier, 'OMKG:kgsavequery:ReplaceFailed')
                testCase.verifySubstring(ME.message, 'The old query was stored again')
                testCase.verifyEqual(ME.cause{1}.identifier, 'EBRAINS:KG_API:saveQuery:BadGateway')
            end
            restored = testCase.Client.SavedQueries;
            testCase.verifyNumElements(restored, 1)
            testCase.verifyEqual(restored.Identifier, testCase.StoredUUID)
            testCase.verifyEqual(optionValue(restored.Options, "space"), "collab-lab")
            % The old query is sent back with its keys as the KG returned them
            testCase.verifySubstring(restored.Payload, ...
                '"https://core.kg.ebrains.eu/vocab/query/meta":{"https://core.kg.ebrains.eu/vocab/query/name":"stored"}')
            testCase.verifyTrue(startsWith(restored.Payload, "{") && endsWith(restored.Payload, "}"))
            testCase.verifyFalse(contains(restored.Payload, '"message"'))
        end

        function testFailedRestoreWritesTheOldQueryToAFile(testCase)
            testCase.Client.addStoredQuery(testCase.StoredUUID, "collab-lab")
            testCase.Client.setSaveQueryError( ...
                MException("EBRAINS:KG_API:saveQuery:Forbidden", "Forbidden"), 2);
            existingFiles = string({dir(fullfile(tempdir, "kgsavequery-*.json")).name});

            try
                testCase.save(Identifier=testCase.StoredUUID);
                testCase.verifyFail("kgsavequery did not error.")
            catch ME
                testCase.verifyEqual(ME.identifier, 'OMKG:kgsavequery:ReplaceFailed')
                testCase.verifySubstring(ME.message, 'Storing the old query again failed too')
            end

            newFiles = setdiff(string({dir(fullfile(tempdir, "kgsavequery-*.json")).name}), existingFiles);
            testCase.assertNumElements(newFiles, 1)
            filePath = fullfile(tempdir, newFiles);
            testCase.addTeardown(@delete, filePath)
            testCase.verifySubstring(ME.message, char(filePath))
            testCase.verifySubstring(fileread(filePath), ...
                '"https://core.kg.ebrains.eu/vocab/query/meta":{"https://core.kg.ebrains.eu/vocab/query/name":"stored"}')
        end

        function testUncertainSaveWithAQueryStoredIsNotRestored(testCase)
            % After a 502 the KG may have stored the new query
            testCase.Client.addStoredQuery(testCase.StoredUUID, "collab-lab")
            testCase.Client.setSaveQueryError( ...
                MException("EBRAINS:KG_API:saveQuery:BadGateway", "Bad gateway"), 1, ...
                StoredAnyway=true);

            testCase.verifyError(@() testCase.save(Identifier=testCase.StoredUUID), ...
                "OMKG:kgsavequery:ReplaceUncertain")
            testCase.verifyEmpty(testCase.Client.SavedQueries, ...
                "The old query should not be stored over what the KG holds")
        end

        function testTimeoutWithoutAQueryStoredRestoresTheOldQuery(testCase)
            testCase.Client.addStoredQuery(testCase.StoredUUID, "collab-lab")
            testCase.Client.setSaveQueryError( ...
                MException("MATLAB:webservices:Timeout", "Timed out"), 1);

            testCase.verifyError(@() testCase.save(Identifier=testCase.StoredUUID), ...
                "OMKG:kgsavequery:ReplaceFailed")
            testCase.verifyNumElements(testCase.Client.SavedQueries, 1)
        end

        function testTextThatIsNotJsonIsRefusedBeforeAnyRequest(testCase)
            % For example a file name passed without fileread
            testCase.Client.addStoredQuery(testCase.StoredUUID, "collab-lab")

            testCase.verifyError(@() kgsavequery("datasetsByName.json", ...
                Identifier=testCase.StoredUUID, Client=testCase.Client, ...
                InstanceClient=testCase.InstanceClient), "OMKG:kgsavequery:InvalidQuery")
            testCase.verifyEqual(testCase.InstanceClient.getCallCount("deleteInstance"), 0)
            testCase.verifyEmpty(testCase.Client.SavedQueries)
        end

        function testJsonSyntaxErrorIsRefused(testCase)
            testCase.verifyError(@() kgsavequery('{"meta": {"name": "datasets"}', ...
                Client=testCase.Client, InstanceClient=testCase.InstanceClient), ...
                "OMKG:kgsavequery:InvalidQuery")
            testCase.verifyEmpty(testCase.Client.SavedQueries)
        end

        function testJsonArrayIsRefused(testCase)
            testCase.verifyError(@() kgsavequery('[{"meta": {}}]', ...
                Client=testCase.Client, InstanceClient=testCase.InstanceClient), ...
                "OMKG:kgsavequery:InvalidQuery")
        end

        function testQueryTypedRecordOfAnotherTypeIsRefused(testCase)
            % An instance that a query was merged into keeps its own type
            testCase.Client.addStoredQuery(testCase.StoredUUID, "dataset", ...
                OtherTypes="https://openminds.om-i.org/types/Dataset")

            testCase.verifyError(@() testCase.save(Identifier=testCase.StoredUUID), ...
                "OMKG:kgsavequery:NotAQuery")
            testCase.verifyEqual(testCase.InstanceClient.getCallCount("deleteInstance"), 0)
            testCase.verifyEmpty(testCase.Client.SavedQueries)
        end

        function testQueryTypedRecordWithOpenMindsPropertiesIsRefused(testCase)
            testCase.Client.addStoredQuery(testCase.StoredUUID, "dataset", ...
                Members='"https://openminds.om-i.org/props/fullName":"A dataset"')

            testCase.verifyError(@() testCase.save(Identifier=testCase.StoredUUID), ...
                "OMKG:kgsavequery:NotAQuery")
            testCase.verifyEqual(testCase.InstanceClient.getCallCount("deleteInstance"), 0)
        end

        function testServerIsForwarded(testCase)
            testCase.save(Server="prod");

            testCase.verifyEqual(optionValue(testCase.Client.SavedQueries.Options, "Server"), ...
                ebrains.kg.enum.KGServer("prod"))
        end

        function testInvalidIdentifierErrors(testCase)
            testCase.verifyError(@() testCase.save(Identifier="not-a-uuid"), "OMKG:validator:InvalidUUID")
            testCase.verifyEmpty(testCase.Client.SavedQueries)
        end
    end

    methods (Access = private)
        function identifier = save(testCase, options)
        % save - Call kgsavequery with the test's query and mock clients
            arguments
                testCase
                options.Identifier (1,1) string
                options.Space (1,1) string
                options.Server (1,1) string
            end
            args = namedargs2cell(options);
            identifier = kgsavequery(testCase.Query, args{:}, Client=testCase.Client, ...
                InstanceClient=testCase.InstanceClient);
        end
    end
end

function value = optionValue(options, name)
% optionValue - The value that follows a name in a name-value cell array
    isName = cellfun(@(option) isequal(option, name), options);
    value = options{find(isName, 1) + 1};
end
