classdef KgsavequeryTest < matlab.unittest.TestCase
% KgsavequeryTest - Store queries with kgsavequery (mock KGQueriesMockClient)

    properties (Constant)
        Query = '{"@context":{"@vocab":"https://core.kg.ebrains.eu/vocab/query/"},"meta":{"name":"datasets"}}'
        StoredUUID = "12345678-1234-5678-9012-123456789012"
    end

    properties
        Client omkg.test.helper.mock.KGQueriesMockClient
    end

    methods (TestMethodSetup)
        function isolate(testCase)
            testCase.applyFixture(omkg.test.fixtures.PreferencesFixture());
            testCase.Client = omkg.test.helper.mock.KGQueriesMockClient();
        end
    end

    methods (Test)
        function testNewQueryIsStoredInThePrivateSpace(testCase)
            identifier = kgsavequery(testCase.Query, Client=testCase.Client);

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
            first = kgsavequery(testCase.Query, Client=testCase.Client);
            second = kgsavequery(testCase.Query, Client=testCase.Client);

            testCase.verifyNotEqual(first, second)
        end

        function testNewQueryInAGivenSpace(testCase)
            kgsavequery(testCase.Query, Space="collab-lab", Client=testCase.Client);

            testCase.verifyEqual(optionValue(testCase.Client.SavedQueries.Options, "space"), ...
                "collab-lab")
        end

        function testReplacingAQuerySendsNoSpace(testCase)
            identifier = kgsavequery(testCase.Query, ...
                Identifier=omkg.internal.constants.KgInstanceIRIPrefix + "/" + testCase.StoredUUID, ...
                Client=testCase.Client);

            saved = testCase.Client.SavedQueries;
            testCase.verifyEqual(saved.Identifier, testCase.StoredUUID)
            testCase.verifyFalse(any(cellfun(@(option) isequal(option, "space"), saved.Options)))
            testCase.verifyEqual(identifier, ...
                omkg.internal.constants.KgInstanceIRIPrefix + "/" + testCase.StoredUUID)
        end

        function testReplacingAQueryWithASpaceSendsIt(testCase)
            kgsavequery(testCase.Query, Identifier=testCase.StoredUUID, Space="collab-lab", ...
                Client=testCase.Client);

            testCase.verifyEqual(optionValue(testCase.Client.SavedQueries.Options, "space"), ...
                "collab-lab")
        end

        function testServerIsForwarded(testCase)
            kgsavequery(testCase.Query, Server="prod", Client=testCase.Client);

            testCase.verifyEqual(optionValue(testCase.Client.SavedQueries.Options, "Server"), ...
                ebrains.kg.enum.KGServer("prod"))
        end

        function testInvalidIdentifierErrors(testCase)
            testCase.verifyError(@() kgsavequery(testCase.Query, Identifier="not-a-uuid", ...
                Client=testCase.Client), "OMKG:validator:InvalidUUID")
            testCase.verifyEmpty(testCase.Client.SavedQueries)
        end
    end
end

function value = optionValue(options, name)
% optionValue - The value that follows a name in a name-value cell array
    isName = cellfun(@(option) isequal(option, name), options);
    value = options{find(isName, 1) + 1};
end
