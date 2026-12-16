classdef KgsaveMatchTest < matlab.unittest.TestCase
% KgsaveMatchTest - kgsave matches new instances against existing KG instances
%
%   With NewInstanceSaveMode "match", kgsave runs one existence query per
%   instance without a KG identifier, on the identifying properties of its
%   type, and saves to the KG instance it finds instead of creating one.
%   With "create" it creates without querying. The KG clients are mocks:
%   KGIntancesAPIMockClient for instances, KGQueriesMockClient for queries.

    properties (Constant)
        ExistingPersonIri = "https://kg.ebrains.eu/api/instances/b1b2c3d4-0000-4000-8000-000000000001"
        OtherPersonIri = "https://kg.ebrains.eu/api/instances/b1b2c3d4-0000-4000-8000-000000000002"
        CreatedIri = "https://kg.ebrains.eu/api/instances/b1b2c3d4-0000-4000-8000-000000000003"
    end

    properties
        InstanceClient omkg.test.helper.mock.KGIntancesAPIMockClient
        QueryClient omkg.test.helper.mock.KGQueriesMockClient
    end

    methods (TestClassSetup)
        function setupEnvironment(testCase)
            testCase.applyFixture(omkg.test.fixtures.KgOpenMindsVersionFixture());
        end
    end

    methods (TestMethodSetup)
        function createClients(testCase)
            % Each test starts with no recorded KG values, so an Update
            % sends every property set (see omkg.internal.ReadValueRecord).
            omkg.internal.ReadValueRecord.instance(Reset=true);
            testCase.addTeardown(@() omkg.internal.ReadValueRecord.instance(Reset=true));
            testCase.applyFixture(omkg.test.fixtures.PreferencesFixture());
            testCase.InstanceClient = omkg.test.helper.mock.KGIntancesAPIMockClient();
            % The KG answers a create request with the full IRI of the
            % new instance.
            testCase.InstanceClient.setCreateResponse(struct('data', ...
                struct('x_id', testCase.CreatedIri)));
            testCase.QueryClient = omkg.test.helper.mock.KGQueriesMockClient();
        end
    end

    methods (Test)
        function testDefaultModeIsMatch(testCase)
            omkg.getpref().reset()
            testCase.verifyEqual(omkg.getpref("NewInstanceSaveMode"), "match")
        end

        function testNoMatchCreatesInstance(testCase)
            person = testCase.createPerson();

            id = testCase.save(person, "match");

            testCase.verifyNumElements(testCase.QueryClient.Queries, 1, ...
                'Expected one existence query for the new instance')
            testCase.verifyEqual(testCase.InstanceClient.getCallCount('createNewInstanceWithId'), 1)
            testCase.verifyEqual(testCase.InstanceClient.getCallCount('updateInstance'), 0)
            testCase.verifyEqual(string(person.id), id, ...
                'Expected the created KG identifier to be written to the instance')
        end

        function testOneMatchUpdatesThatInstance(testCase)
            testCase.QueryClient.addQueryResponse(struct('x_id', testCase.ExistingPersonIri));
            person = testCase.createPerson();

            id = testCase.save(person, "match");

            testCase.verifyEqual(id, testCase.ExistingPersonIri)
            testCase.verifyEqual(string(person.id), testCase.ExistingPersonIri, ...
                'Expected the matched KG identifier to be written to the instance')
            testCase.verifyEqual(testCase.InstanceClient.getCallCount('createNewInstanceWithId'), 0)
            updateCall = testCase.InstanceClient.getLastCallFor('updateInstance');
            testCase.verifyEqual(string(updateCall.args{1}), ...
                omkg.internal.util.getIdentifierUUID(testCase.ExistingPersonIri))
        end

        function testLogMarksAMatchedInstance(testCase)
            testCase.QueryClient.addQueryResponse(struct('x_id', testCase.ExistingPersonIri));

            [~, log] = kgsave(testCase.createPerson(), Client=testCase.InstanceClient, ...
                QueryClient=testCase.QueryClient, NewInstanceSaveMode="match", Verbose=false);

            testCase.verifyEqual(log.Action, "update")
            testCase.verifyEqual(log.Identifier, testCase.ExistingPersonIri)
            testCase.verifyTrue(log.Matched)
        end

        function testSeveralMatchesRaiseError(testCase)
            testCase.QueryClient.addQueryResponse(struct('x_id', ...
                {testCase.ExistingPersonIri, testCase.OtherPersonIri}));
            person = testCase.createPerson();

            % verifyError returns the outputs of the function, not the
            % error, so the error is caught here to read its cause.
            try
                testCase.save(person, "match");
                saveError = MException.empty();
            catch saveError
                % Inspected below
            end
            testCase.assertNotEmpty(saveError, 'Expected kgsave to error')
            testCase.verifyEqual(saveError.identifier, 'OMKG:kgsave:SaveFailed')
            testCase.verifyEqual(saveError.cause{1}.identifier, ...
                'OMKG:KGMetadataStore:AmbiguousMatch')
            testCase.verifyEqual(testCase.InstanceClient.getCallCount('createNewInstanceWithId'), 0)
        end

        function testReplaceOnMatchIsRefused(testCase)
            testCase.QueryClient.addQueryResponse(struct('x_id', testCase.ExistingPersonIri));
            person = testCase.createPerson();

            testCase.verifyError(@() kgsave(person, Client=testCase.InstanceClient, ...
                QueryClient=testCase.QueryClient, NewInstanceSaveMode="match", ...
                SaveMode="Replace", Verbose=false), ...
                'OMKG:KGMetadataStore:ReplaceOnMatchedInstance')
            testCase.verifyEqual(testCase.InstanceClient.getCallCount('replaceInstance'), 0)
            testCase.verifyEqual(testCase.InstanceClient.getCallCount('createNewInstanceWithId'), 0)
            testCase.verifyEqual(testCase.InstanceClient.getCallCount('updateInstance'), 0)
        end

        function testReplaceOnMatchOfLinkedInstanceWritesNothing(testCase)
            % The linked contact information is matched; the person is
            % not. Nothing is written, not even the person, which the
            % save would otherwise create.
            contact = openminds.core.actors.ContactInformation('email', "jane@example.org");
            person = testCase.createPerson();
            person.contactInformation = contact;
            existingContactIri = "https://kg.ebrains.eu/api/instances/b1b2c3d4-0000-4000-8000-000000000004";
            % The walk reaches the person first, then the contact.
            testCase.QueryClient.addQueryResponse([]);
            testCase.QueryClient.addQueryResponse(struct('x_id', existingContactIri));

            testCase.verifyError(@() kgsave(person, Client=testCase.InstanceClient, ...
                QueryClient=testCase.QueryClient, NewInstanceSaveMode="match", ...
                SaveMode="Replace", Verbose=false), ...
                'OMKG:KGMetadataStore:ReplaceOnMatchedInstance')
            testCase.verifyEmpty(testCase.InstanceClient.Calls)
        end

        function testReplaceWithoutMatchCreatesWithOneQuery(testCase)
            person = testCase.createPerson();

            kgsave(person, Client=testCase.InstanceClient, QueryClient=testCase.QueryClient, ...
                NewInstanceSaveMode="match", SaveMode="Replace", Verbose=false);

            testCase.verifyNumElements(testCase.QueryClient.Queries, 1, ...
                'The query run by the Replace check must not run again in the save')
            testCase.verifyEqual(testCase.InstanceClient.getCallCount('createNewInstanceWithId'), 1)
        end

        function testUpdateOnMatchIsAllowed(testCase)
            testCase.QueryClient.addQueryResponse(struct('x_id', testCase.ExistingPersonIri));
            person = testCase.createPerson();

            kgsave(person, Client=testCase.InstanceClient, QueryClient=testCase.QueryClient, ...
                NewInstanceSaveMode="match", SaveMode="Update", Verbose=false);

            testCase.verifyEqual(testCase.InstanceClient.getCallCount('updateInstance'), 1)
        end

        function testCreateModeDoesNotQuery(testCase)
            person = testCase.createPerson();

            testCase.save(person, "create");

            testCase.verifyEmpty(testCase.QueryClient.Queries)
            testCase.verifyEqual(testCase.InstanceClient.getCallCount('createNewInstanceWithId'), 1)
        end

        function testOptionOverridesPreference(testCase)
            omkg.setpref("NewInstanceSaveMode", "match")

            testCase.save(testCase.createPerson(), "create");

            testCase.verifyEmpty(testCase.QueryClient.Queries)
        end

        function testPreferenceSetsDefault(testCase)
            omkg.setpref("NewInstanceSaveMode", "create")

            kgsave(testCase.createPerson(), Client=testCase.InstanceClient, ...
                QueryClient=testCase.QueryClient, Verbose=false);

            testCase.verifyEmpty(testCase.QueryClient.Queries)
        end

        function testQueryFiltersOnIdentifyingProperties(testCase)
            testCase.save(testCase.createPerson(), "match");

            query = jsondecode(testCase.QueryClient.Queries(1));
            testCase.verifyEqual(string(query.meta.type), "https://openminds.om-i.org/types/Person")
            filters = query.structure(2:end);
            if ~iscell(filters)
                filters = num2cell(filters);
            end
            % jsondecode returns the list as a column
            paths = reshape(cellfun(@(p) string(p.path), filters), 1, []);
            values = reshape(cellfun(@(p) string(p.filter.value), filters), 1, []);
            testCase.verifyEqual(paths, ["https://openminds.om-i.org/props/givenName", ...
                "https://openminds.om-i.org/props/familyName"])
            testCase.verifyEqual(values, ["Jane", "Doe"])
            testCase.verifyTrue(all(cellfun(@(p) string(p.filter.op), filters) == "EQUALS"))
        end

        function testQueryRunsOnInProgressStage(testCase)
            testCase.save(testCase.createPerson(), "match");

            options = testCase.QueryClient.QueryOptions{1};
            stageIndex = find(strcmp(string(options(1:2:end)), "stage"));
            testCase.verifyEqual(string(options{2*stageIndex}), "IN_PROGRESS")
        end

        function testEmptyIdentifyingValueCreatesWithoutQuery(testCase)
            % familyName is an identifying property of Person; without it
            % there is nothing to match on.
            person = openminds.core.actors.Person('givenName', "Jane");

            testCase.save(person, "match");

            testCase.verifyEmpty(testCase.QueryClient.Queries)
            testCase.verifyEqual(testCase.InstanceClient.getCallCount('createNewInstanceWithId'), 1)
        end

        function testOneQueryPerNewInstance(testCase)
            people = [testCase.createPerson(), ...
                openminds.core.actors.Person('givenName', "John", 'familyName', "Smith")];

            testCase.save(people, "match");

            testCase.verifyNumElements(testCase.QueryClient.Queries, 2)
        end

        function testSameValuesTwiceCreateOneInstance(testCase)
            % The KG does not list an instance in query results right after
            % it is created. The second instance with the same identifying
            % values is matched to the first one without a second query.
            people = [testCase.createPerson(), testCase.createPerson()];

            ids = testCase.save(people, "match");

            testCase.verifyNumElements(testCase.QueryClient.Queries, 1)
            testCase.verifyEqual(testCase.InstanceClient.getCallCount('createNewInstanceWithId'), 1)
            testCase.verifyEqual(ids(2), ids(1))
        end

        function testInstanceWithKgIdentifierIsNotMatched(testCase)
            person = testCase.createPerson();
            person.id = testCase.ExistingPersonIri;

            testCase.save(person, "match");

            testCase.verifyEmpty(testCase.QueryClient.Queries)
            testCase.verifyEqual(testCase.InstanceClient.getCallCount('updateInstance'), 1)
        end

        function testLinkedInstanceIsMatchedById(testCase)
            % An identifying property that holds a link is matched by the
            % KG identifier of the linked instance: AccountInformation is
            % identified by its service (a link) and its userName.
            service = openminds.core.products.WebService('shortName', "TestService");
            service.id = testCase.OtherPersonIri;
            account = openminds.core.actors.AccountInformation( ...
                'service', service, 'userName', "jdoe");

            testCase.save(account, "match");

            query = jsondecode(testCase.QueryClient.Queries(1));
            serviceFilter = testCase.findQueryProperty(query, "service");
            testCase.verifyEqual(string(serviceFilter.structure.path), "@id")
            testCase.verifyEqual(string(serviceFilter.structure.filter.value), testCase.OtherPersonIri)
        end

        function testEmbeddedInstanceIsMatchedByItsIdentifyingProperties(testCase)
            % File is identified by its IRI and its hash; Hash is embedded
            % and identified by its algorithm and digest.
            file = openminds.core.data.File( ...
                'IRI', "https://example.org/data/file.nii", ...
                'hash', openminds.core.data.Hash('algorithm', "MD5", 'digest', "abc123"));

            testCase.save(file, "match");

            query = jsondecode(testCase.QueryClient.Queries(1));
            hashFilter = testCase.findQueryProperty(query, "hash");
            nested = hashFilter.structure;
            if ~iscell(nested)
                nested = num2cell(nested);
            end
            values = reshape(cellfun(@(p) string(p.filter.value), nested), 1, []);
            testCase.verifyEqual(values, ["MD5", "abc123"])
        end
    end

    methods (Access = private)
        function ids = save(testCase, instances, newInstanceSaveMode)
            ids = kgsave(instances, Client=testCase.InstanceClient, ...
                QueryClient=testCase.QueryClient, ...
                NewInstanceSaveMode=newInstanceSaveMode, Verbose=false);
        end
    end

    methods (Static, Access = private)
        function queryProperty = findQueryProperty(query, propertyName)
            % The query property that filters on propertyName
            structure = query.structure;
            if ~iscell(structure)
                structure = num2cell(structure);
            end
            isMatch = cellfun(@(p) isfield(p, 'path') ...
                && string(p.path) == "https://openminds.om-i.org/props/" + propertyName, structure);
            queryProperty = structure{find(isMatch, 1)};
        end

        function person = createPerson()
            person = openminds.core.actors.Person('givenName', "Jane", 'familyName', "Doe");
        end
    end
end
