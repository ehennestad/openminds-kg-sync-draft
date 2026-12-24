classdef KgcountTest < matlab.unittest.TestCase
% KgcountTest - Count the instances of a type with kgcount
%
%   Without Filter, kgcount reads the total from one listInstances
%   response (mock KGIntancesAPIMockClient). With Filter, it pages
%   through the identifiers the Filter query returns (mock
%   KGQueriesMockClient).

    properties (Constant)
        KgPrefix = "https://kg.ebrains.eu/api/instances/"
    end

    properties
        Client omkg.test.helper.mock.KGIntancesAPIMockClient
        QueryClient omkg.test.helper.mock.KGQueriesMockClient
    end

    methods (TestClassSetup)
        function setupEnvironment(testCase)
            testCase.applyFixture(omkg.test.fixtures.KgOpenMindsVersionFixture());
        end
    end

    methods (TestMethodSetup)
        function isolate(testCase)
            testCase.applyFixture(omkg.test.fixtures.PreferencesFixture());
            testCase.Client = omkg.test.helper.mock.KGIntancesAPIMockClient();
            testCase.QueryClient = omkg.test.helper.mock.KGQueriesMockClient();
        end
    end

    methods (Test)
        function testCountIsTheTotalTheKgReports(testCase)
            testCase.Client.ListResponse = repmat({struct('x_id', "id")}, 1, 7);

            count = kgcount("Person", Space="common", Client=testCase.Client, ...
                QueryClient=testCase.QueryClient);

            testCase.verifyEqual(count, 7)
            call = testCase.Client.getLastCallFor('listInstances');
            testCase.verifyTrue(call.options.RawOutput)
            testCase.verifyEqual(call.options.requiredParams.space, "common")
            testCase.verifyEqual(call.options.optionalParams.size, uint64(1))
            testCase.verifyTrue(call.options.optionalParams.returnTotalResults)
            testCase.verifyEmpty(testCase.QueryClient.Queries)
        end

        function testStageAndServerAreForwarded(testCase)
            testCase.Client.ListResponse = {};

            count = kgcount("Person", Stage="IN_PROGRESS", Server="PROD", ...
                Client=testCase.Client, QueryClient=testCase.QueryClient);

            testCase.verifyEqual(count, 0)
            call = testCase.Client.getLastCallFor('listInstances');
            testCase.verifyEqual(call.options.requiredParams.stage, ebrains.kg.enum.KGStage.IN_PROGRESS)
            testCase.verifyEqual(call.options.serverOptions.Server, ebrains.kg.enum.KGServer.PROD)
        end

        function testCountsEveryReadableSpaceByDefault(testCase)
            testCase.Client.ListResponse = {};

            kgcount("Person", Client=testCase.Client, QueryClient=testCase.QueryClient);

            call = testCase.Client.getLastCallFor('listInstances');
            testCase.verifyEqual(call.options.requiredParams.space, "")
        end

        function testFilterQueryRunsOverEveryReadableSpaceByDefault(testCase)
            kgcount("Person", Filter=struct("familyName", "Doe"), ...
                Client=testCase.Client, QueryClient=testCase.QueryClient);

            options = testCase.QueryClient.QueryOptions{1};
            testCase.verifyFalse(any(cellfun(@(option) isequal(option, "restrictToSpaces"), options)))
        end

        function testFilterCountsTheMatchesOfEveryPage(testCase)
            testCase.QueryClient.addQueryResponse(testCase.createMatches(1000));
            testCase.QueryClient.addQueryResponse(testCase.createMatches(234));

            count = kgcount("Person", Space="common", Filter=struct("familyName", "Doe"), ...
                Client=testCase.Client, QueryClient=testCase.QueryClient);

            testCase.verifyEqual(count, 1234)
            testCase.verifyNumElements(testCase.QueryClient.Queries, 3, ...
                'Paging stops after the first request that returns no match')
            offsets = cellfun(@(options) optionValue(options, "from"), ...
                testCase.QueryClient.QueryOptions);
            testCase.verifyEqual(offsets, [0, 1000, 1234])
            testCase.verifyEqual(testCase.Client.getCallCount('listInstances'), 0)
            testCase.verifyEqual(testCase.Client.getCallCount('getInstancesBulk'), 0)
        end

        function testFilterQueryIsTheQueryKglistRuns(testCase)
            filter = struct("familyName", "Doe");

            kgcount("Person", Space="common", Filter=filter, ...
                Client=testCase.Client, QueryClient=testCase.QueryClient);

            testCase.verifyEqual(testCase.QueryClient.Queries(1), ...
                omkg.internal.kg.buildFilterQuery("Person", filter))
            testCase.verifyEqual(optionValue(testCase.QueryClient.QueryOptions{1}, "restrictToSpaces"), ...
                "common")
        end

        function testFilterWithoutMatchesCountsZero(testCase)
            count = kgcount("Person", Filter=struct("familyName", "Nobody"), ...
                Client=testCase.Client, QueryClient=testCase.QueryClient);

            testCase.verifyEqual(count, 0)
            testCase.verifyNumElements(testCase.QueryClient.Queries, 1)
        end

        function testUnknownFilterPropertyErrors(testCase)
            testCase.verifyError(@() kgcount("Person", Filter=struct("notAProperty", "x"), ...
                Client=testCase.Client, QueryClient=testCase.QueryClient), ...
                "OMKG:validator:InvalidPropertyName")
        end

        function testUnmatchableFilterErrors(testCase)
            testCase.verifyError(@() kgcount("Person", Filter=struct("familyName", ""), ...
                Client=testCase.Client, QueryClient=testCase.QueryClient), ...
                "OMKG:Filter:InvalidFilter")
            testCase.verifyEmpty(testCase.QueryClient.Queries)
        end
    end

    methods (Access = private)
        function result = createMatches(testCase, numMatches)
        % createMatches - A query result with numMatches identifiers
            ids = testCase.KgPrefix + compose("%08d-0000-4000-8000-000000000000", (1:numMatches)');
            result = struct('x_id', num2cell(ids));
        end
    end
end

function value = optionValue(options, name)
% optionValue - The value that follows a name in a name-value cell array
    isName = cellfun(@(option) isequal(option, name), options);
    value = options{find(isName, 1) + 1};
end
