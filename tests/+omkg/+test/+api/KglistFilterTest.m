classdef KglistFilterTest < matlab.unittest.TestCase
% KglistFilterTest - List the instances whose properties hold given values with kglist Filter
%
%   With Filter, kglist queries the KG for the identifiers of the matching
%   instances (mock KGQueriesMockClient) and downloads them in one bulk
%   request (mock KGIntancesAPIMockClient).

    properties (Constant)
        KgPrefix = "https://kg.ebrains.eu/api/instances/"
        PropertyPrefix = "https___openminds_om_i_org_props_"
        Uuids = "d1b2c3d4-0000-4000-8000-00000000000" + ["1", "2"]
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
            import matlab.unittest.fixtures.TemporaryFolderFixture
            testCase.applyFixture(omkg.test.fixtures.PreferencesFixture());
            tempFolder = testCase.applyFixture(TemporaryFolderFixture);
            omkg.internal.ControlledInstanceCache.instance( ...
                'Reset', true, 'File', fullfile(tempFolder.Folder, "cache.json"));
            testCase.addTeardown(@() omkg.internal.ControlledInstanceCache.instance('Reset', true));
            omkg.internal.DroppedValueLog.instance(Reset=true);
            testCase.addTeardown(@() omkg.internal.DroppedValueLog.instance(Reset=true));

            testCase.Client = omkg.test.helper.mock.KGIntancesAPIMockClient();
            testCase.QueryClient = omkg.test.helper.mock.KGQueriesMockClient();
        end
    end

    methods (Test)
        function testFilterListsTheMatchingInstances(testCase)
            testCase.queueMatches(testCase.Uuids);

            people = kglist("Person", Space="common", Filter=struct("familyName", "Doe"), ...
                Client=testCase.Client, QueryClient=testCase.QueryClient);

            testCase.verifyClass(people, 'openminds.core.actors.Person')
            testCase.verifyEqual(string({people.id}), testCase.KgPrefix + testCase.Uuids)
            testCase.verifyEqual(testCase.Client.getCallCount('listInstances'), 0)
            bulkCall = testCase.Client.getLastCallFor('getInstancesBulk');
            testCase.verifyEqual(bulkCall.args{1}, testCase.Uuids)
        end

        function testEveryFilterIsARequiredQueryProperty(testCase)
            kglist("Person", Filter=struct("familyName", "Doe", "givenName", "Jane"), ...
                Client=testCase.Client, QueryClient=testCase.QueryClient);

            structure = testCase.queryStructure(1);
            testCase.verifyEqual(structure{1}.path, '@id')
            filters = reshape(structure(2:end), 1, []);
            paths = cellfun(@(item) string(item.path), filters);
            testCase.verifyEqual(sort(paths), ...
                sort(openminds.constant.PropertyIRIPrefix + ["familyName", "givenName"]))
            testCase.verifyTrue(all(cellfun(@(item) item.required, filters)))
            values = cellfun(@(item) string(item.filter.value), filters);
            testCase.verifyEqual(sort(values), ["Doe", "Jane"])
            testCase.verifyTrue(all(cellfun(@(item) string(item.filter.op) == "EQUALS", filters)))
        end

        function testQueryOptionsFollowTheListingOptions(testCase)
            kglist("Person", Space="common", Stage="IN_PROGRESS", From=10, Size=5, ...
                Filter=struct("familyName", "Doe"), ...
                Client=testCase.Client, QueryClient=testCase.QueryClient);

            sent = struct(testCase.QueryClient.QueryOptions{1}{:});
            testCase.verifyEqual(sent.restrictToSpaces, "common")
            testCase.verifyEqual(sent.stage, ebrains.kg.enum.KGStage("IN_PROGRESS"))
            testCase.verifyEqual(sent.from, uint64(10))
            testCase.verifyEqual(sent.size, uint64(5))
        end

        function testQueryRunsOverEveryReadableSpaceByDefault(testCase)
            kglist("Person", Filter=struct("familyName", "Doe"), ...
                Client=testCase.Client, QueryClient=testCase.QueryClient);

            sent = struct(testCase.QueryClient.QueryOptions{1}{:});
            testCase.verifyFalse(isfield(sent, "restrictToSpaces"))
        end

        function testQuerySendsTheDefaultSize(testCase)
            kglist("Person", Filter=struct("familyName", "Doe"), ...
                Client=testCase.Client, QueryClient=testCase.QueryClient);

            sent = struct(testCase.QueryClient.QueryOptions{1}{:});
            testCase.verifyEqual(sent.size, uint64(100))
        end

        function testFilterOnALinkedInstanceMatchesItsKgIdentifier(testCase)
            contact = openminds.core.actors.ContactInformation('email', "jane@example.org");
            contact.id = testCase.KgPrefix + testCase.Uuids(1);

            kglist("Person", Filter=struct("contactInformation", contact), ...
                Client=testCase.Client, QueryClient=testCase.QueryClient);

            structure = testCase.queryStructure(1);
            linkFilter = structure{2}.structure;
            if iscell(linkFilter)
                linkFilter = linkFilter{1};
            end
            testCase.verifyEqual(string(linkFilter.path), "@id")
            testCase.verifyEqual(string(linkFilter.filter.value), contact.id)
        end

        function testFilterOnALibraryInstanceMatchesItsOpenMindsIri(testCase)
            speciesIri = "https://openminds.om-i.org/instances/species/musMusculus";

            kglist("Subject", Filter=struct("species", openminds.instanceFromIRI(speciesIri)), ...
                Client=testCase.Client, QueryClient=testCase.QueryClient);

            structure = testCase.queryStructure(1);
            linkFilter = structure{2}.structure;
            if iscell(linkFilter)
                linkFilter = linkFilter{1};
            end
            testCase.verifyEqual(string(linkFilter.path), "http://schema.org/identifier")
            testCase.verifyEqual(string(linkFilter.filter.value), speciesIri)
        end

        function testLinkedInstanceWithoutKgIdentifierErrors(testCase)
            contact = openminds.core.actors.ContactInformation('email', "jane@example.org");

            testCase.verifyError(@() kglist("Person", Filter=struct("contactInformation", contact), ...
                Client=testCase.Client, QueryClient=testCase.QueryClient), ...
                "OMKG:Filter:InvalidFilter")
            testCase.verifyEmpty(testCase.QueryClient.Queries)
        end

        function testUnknownPropertyErrors(testCase)
            testCase.verifyError(@() kglist("Person", Filter=struct("notAProperty", "x"), ...
                Client=testCase.Client, QueryClient=testCase.QueryClient), ...
                "OMKG:validator:InvalidPropertyName")
        end

        function testNoMatchesReturnsAnEmptyArray(testCase)
            people = kglist("Person", Filter=struct("familyName", "Nobody"), ...
                Client=testCase.Client, QueryClient=testCase.QueryClient);

            testCase.verifyEmpty(people)
            testCase.verifyClass(people, 'openminds.core.actors.Person')
            testCase.verifyEqual(testCase.Client.getCallCount('getInstancesBulk'), 0)
        end

        function testNextPageKeepsTheFilterAndAdvancesTheOffset(testCase)
            testCase.queueMatches(testCase.Uuids);

            [~, nextPage] = kglist("Person", Size=2, Filter=struct("familyName", "Doe"), ...
                Client=testCase.Client, QueryClient=testCase.QueryClient);
            people = nextPage();

            testCase.verifyEmpty(people)
            testCase.verifyEqual(testCase.QueryClient.Queries(2), testCase.QueryClient.Queries(1))
            sent = struct(testCase.QueryClient.QueryOptions{2}{:});
            testCase.verifyEqual(sent.from, uint64(2))
            testCase.verifyEqual(sent.size, uint64(2))
        end
    end

    methods (Access = private)
        function queueMatches(testCase, uuids)
            % Queue the query answer and the bulk download of the matches
            iris = testCase.KgPrefix + uuids;
            testCase.QueryClient.addQueryResponse(struct('x_id', cellstr(iris)));
            nodes = cell(1, numel(uuids));
            for i = 1:numel(uuids)
                nodes{i} = struct('x_id', iris(i), ...
                    'x_type', {{'https://openminds.om-i.org/types/Person'}});
                nodes{i}.(testCase.PropertyPrefix + "familyName") = 'Doe';
            end
            testCase.Client.setBulkResponse(nodes);
        end

        function structure = queryStructure(testCase, index)
            % The structure of a query that kglist sent, decoded
            query = jsondecode(testCase.QueryClient.Queries(index));
            structure = query.structure;
            if ~iscell(structure)
                structure = num2cell(structure);
            end
        end
    end
end
