classdef KgqueryTest < matlab.unittest.TestCase
% KgqueryTest - Run stored and dynamic KG queries with kgquery
%
%   The KG client is the mock KGQueriesMockClient, which records each query
%   and answers with the responses queued on it.

    properties (Constant)
        QueryId = "5a1d0c2e-0000-4000-8000-0000000000aa"
        PersonIri = "https://kg.ebrains.eu/api/instances/d1b2c3d4-0000-4000-8000-000000000001"
        PropertyPrefix = "https___openminds_om_i_org_props_"
    end

    properties
        Client omkg.test.helper.mock.KGQueriesMockClient
    end

    methods (TestClassSetup)
        function setupEnvironment(testCase)
            testCase.applyFixture(omkg.test.fixtures.KgOpenMindsVersionFixture());
        end
    end

    methods (TestMethodSetup)
        function isolate(testCase)
            import matlab.unittest.fixtures.TemporaryFolderFixture
            testCase.applyFixture(omkg.test.fixtures.PreferencesFixture());
            tempFolder = testCase.applyFixture(TemporaryFolderFixture);
            omkg.internal.ControlledInstanceCache.instance( ...
                'Reset', true, 'File', fullfile(tempFolder.Folder, "cache.json"));
            testCase.addTeardown(@() omkg.internal.ControlledInstanceCache.instance('Reset', true));
            omkg.internal.DroppedValueLog.instance(Reset=true);
            testCase.addTeardown(@() omkg.internal.DroppedValueLog.instance(Reset=true));

            testCase.Client = omkg.test.helper.mock.KGQueriesMockClient();
        end
    end

    methods (Test)
        function testStoredQueryReturnsInstances(testCase)
            testCase.Client.addQueryResponse(testCase.createPersonResult());

            people = kgquery(testCase.QueryId, Client=testCase.Client);

            testCase.verifyEqual(testCase.Client.QueryIds, testCase.QueryId)
            testCase.verifyEmpty(testCase.Client.Queries)
            testCase.verifyClass(people, 'openminds.core.actors.Person')
            testCase.verifyEqual(string(people.id), testCase.PersonIri)
            testCase.verifyEqual(people.givenName, "Jane")
        end

        function testStoredQueryAcceptsKgIri(testCase)
            queryIri = omkg.internal.constants.KgInstanceIRIPrefix + "/" + testCase.QueryId;

            kgquery(queryIri, Client=testCase.Client);

            testCase.verifyEqual(testCase.Client.QueryIds, queryIri)
        end

        function testJsonTextIsRunAsDynamicQuery(testCase)
            specification = '{"meta": {"type": "https://openminds.om-i.org/types/Person"}, "structure": []}';
            testCase.Client.addQueryResponse(testCase.createPersonResult());

            people = kgquery(specification, Client=testCase.Client);

            testCase.verifyEqual(testCase.Client.Queries, string(specification))
            testCase.verifyEmpty(testCase.Client.QueryIds)
            testCase.verifyClass(people, 'openminds.core.actors.Person')
        end

        function testInvalidQueryIdentifierErrors(testCase)
            testCase.verifyError(@() kgquery("not-a-query", Client=testCase.Client), ...
                "OMKG:validator:InvalidUUID")
            testCase.verifyEmpty(testCase.Client.QueryIds)
        end

        function testOptionsAreSentToTheKg(testCase)
            parameters = struct('name', "Jane");

            kgquery(testCase.QueryId, Parameters=parameters, Stage="IN_PROGRESS", ...
                Spaces=["myspace", "common"], From=10, Size=5, Client=testCase.Client);

            sent = struct(testCase.Client.QueryByIdOptions{1}{:});
            testCase.verifyEqual(sent.QueryParameters, parameters)
            testCase.verifyEqual(sent.stage, ebrains.kg.enum.KGStage("IN_PROGRESS"))
            testCase.verifyEqual(sent.restrictToSpaces, ["myspace", "common"])
            testCase.verifyEqual(sent.from, uint64(10))
            testCase.verifyEqual(sent.size, uint64(5))
        end

        function testDefaultsSendNoSpacesAndSize100(testCase)
            % The KG returns every result of a request without size
            kgquery(testCase.QueryId, Client=testCase.Client);

            sent = struct(testCase.Client.QueryByIdOptions{1}{:});
            testCase.verifyFalse(isfield(sent, 'restrictToSpaces'))
            testCase.verifyEqual(sent.size, uint64(100))
        end

        function testAsOpenMINDSFalseReturnsTheData(testCase)
            rows = struct('name', {"a", "b"}, 'count', {1, 2});
            testCase.Client.addQueryResponse(rows);

            results = kgquery(testCase.QueryId, AsOpenMINDS=false, Client=testCase.Client);

            testCase.verifyEqual(results, rows)
        end

        function testResultWithoutTypeErrors(testCase)
            testCase.Client.addQueryResponse(struct('x_id', testCase.PersonIri, 'name', "a"));

            testCase.verifyError(@() kgquery(testCase.QueryId, Client=testCase.Client), ...
                "OMKG:kgquery:NotInstanceShaped")
        end

        function testNoResultsReturnsEmptyCell(testCase)
            results = kgquery(testCase.QueryId, Client=testCase.Client);

            testCase.verifyEqual(results, cell(1, 0))
        end

        function testResultsOfSeveralTypesReturnCell(testCase)
            organization = struct();
            organization.x_id = "https://kg.ebrains.eu/api/instances/d1b2c3d4-0000-4000-8000-000000000002";
            organization.x_type = {'https://openminds.om-i.org/types/Organization'};
            organization.(testCase.PropertyPrefix + "fullName") = 'Lab';
            testCase.Client.addQueryResponse({testCase.createPersonResult(), organization});

            results = kgquery(testCase.QueryId, Client=testCase.Client);

            testCase.verifyClass(results, 'cell')
            testCase.verifyEqual(cellfun(@class, results, 'UniformOutput', false), ...
                {'openminds.core.actors.Person', 'openminds.core.actors.Organization'})
        end

        function testNextPageAdvancesOffsetAndKeepsOptions(testCase)
            page = [testCase.createPersonResult(), testCase.createPersonResult()];
            page(2).x_id = "https://kg.ebrains.eu/api/instances/d1b2c3d4-0000-4000-8000-000000000003";
            testCase.Client.addQueryResponse(page);

            [~, nextPage] = kgquery(testCase.QueryId, Size=2, Spaces="myspace", ...
                Client=testCase.Client);
            nextPage();

            sent = struct(testCase.Client.QueryByIdOptions{2}{:});
            testCase.verifyEqual(sent.from, uint64(2))
            testCase.verifyEqual(sent.size, uint64(2))
            testCase.verifyEqual(sent.restrictToSpaces, "myspace")
            testCase.verifyEqual(testCase.Client.QueryIds, [testCase.QueryId, testCase.QueryId])
        end
    end

    methods (Access = private)
        function result = createPersonResult(testCase)
            % A query result in instance shape, decoded by jsondecode
            result = struct();
            result.x_id = testCase.PersonIri;
            result.x_type = {'https://openminds.om-i.org/types/Person'};
            result.(testCase.PropertyPrefix + "givenName") = 'Jane';
            result.(testCase.PropertyPrefix + "familyName") = 'Doe';
        end
    end
end
