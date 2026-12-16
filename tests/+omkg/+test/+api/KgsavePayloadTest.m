classdef KgsavePayloadTest < matlab.unittest.TestCase
% KgsavePayloadTest - What kgsave sends for embedded values, library terms, mixed-type and shared links
%
%   Embedded values are written inside the payload of the instance that
%   holds them and are not created on their own. Library instances
%   (controlled terms, units) are linked by their openMINDS IRI and not
%   created. Linked instances, also those of a property that accepts
%   several types, are created first, and the payload links to the KG IRI
%   each was given. An instance reached more than once in one call is
%   written once. The KG client is the mock KGIntancesAPIMockClient,
%   which answers a create with the full KG IRI of the new instance.

    properties (Constant)
        PropertyPrefix = "https___openminds_om_i_org_props_"
        LibraryPrefix = "https://openminds.om-i.org/instances/"
    end

    properties
        MockClient omkg.test.helper.mock.KGIntancesAPIMockClient
    end

    methods (TestClassSetup)
        function setupEnvironment(testCase)
            testCase.applyFixture(omkg.test.fixtures.KgOpenMindsVersionFixture());
        end
    end

    methods (TestMethodSetup)
        function createClient(testCase)
            % Each test starts with no recorded KG values, so an Update
            % sends every property set (see omkg.internal.ReadValueRecord).
            omkg.internal.ReadValueRecord.instance(Reset=true);
            testCase.addTeardown(@() omkg.internal.ReadValueRecord.instance(Reset=true));
            testCase.applyFixture(omkg.test.fixtures.PreferencesFixture());
            testCase.MockClient = omkg.test.helper.mock.KGIntancesAPIMockClient();
        end
    end

    methods (Test)
        function testEmbeddedValueIsSentInline(testCase)
            state = testCase.createSubjectState();

            testCase.save(state);

            calls = testCase.MockClient.getCallsFor('createNewInstanceWithId');
            testCase.assertNumElements(calls, 1, ...
                'Only the subject state is created: the age is embedded and the terms are library instances')
            payload = jsondecode(calls(1).args{2});
            age = payload.(testCase.PropertyPrefix + "age");
            testCase.verifyEqual(string(age.x_type), "https://openminds.om-i.org/types/QuantitativeValue")
            testCase.verifyEqual(age.(testCase.PropertyPrefix + "value"), 12)
        end

        function testLibraryTermInEmbeddedValueIsLinkedByIri(testCase)
            testCase.save(testCase.createSubjectState());

            payload = testCase.lastCreatedPayload();
            age = payload.(testCase.PropertyPrefix + "age");
            testCase.verifyEqual(string(age.(testCase.PropertyPrefix + "unit").x_id), ...
                testCase.LibraryPrefix + "unitOfMeasurement/week")
            testCase.verifyEqual(string(payload.(testCase.PropertyPrefix + "ageCategory").x_id), ...
                testCase.LibraryPrefix + "ageCategory/adult")
        end

        function testMixedTypeLinksAreCreatedFirst(testCase)
            person = openminds.core.actors.Person('givenName', "Jane", 'familyName', "Doe");
            organization = openminds.core.actors.Organization('fullName', "Test University");
            datasetVersion = openminds.core.products.DatasetVersion('shortName', "test");
            datasetVersion.author = {person, organization};

            testCase.save(datasetVersion);

            calls = testCase.MockClient.getCallsFor('createNewInstanceWithId');
            testCase.assertNumElements(calls, 3)
            createdTypes = arrayfun(@(call) string(jsondecode(call.args{2}).x_type), calls);
            testCase.verifyEqual(createdTypes(end), "https://openminds.om-i.org/types/DatasetVersion", ...
                'The authors must be created before the dataset version that links to them')

            authorLinks = jsondecode(calls(end).args{2}).(testCase.PropertyPrefix + "author");
            authorIds = string({authorLinks.x_id});
            testCase.verifyEqual(sort(authorIds), sort([string(person.id), string(organization.id)]))
            testCase.verifyTrue(all(startsWith(authorIds, omkg.internal.constants.KgInstanceIRIPrefix)), ...
                'Each author must be linked by the KG IRI it was created with')
        end

        function testLibraryInstanceInMixedTypeLinkIsNotCreated(testCase)
            % species accepts a Species or a Strain; musMusculus is a
            % library Species.
            state = testCase.createSubjectState();
            subject = openminds.core.research.Subject( ...
                'species', openminds.instanceFromIRI(testCase.LibraryPrefix + "species/musMusculus"), ...
                'studiedState', state);

            testCase.save(subject);

            calls = testCase.MockClient.getCallsFor('createNewInstanceWithId');
            testCase.assertNumElements(calls, 2, 'The state and the subject are created, the species is not')
            payload = jsondecode(calls(end).args{2});
            testCase.verifyEqual(string(payload.(testCase.PropertyPrefix + "species").x_id), ...
                testCase.LibraryPrefix + "species/musMusculus")
            testCase.verifyEqual(string(payload.(testCase.PropertyPrefix + "studiedState").x_id), ...
                string(state.id))
        end

        function testLinkedInstanceIsWrittenOnce(testCase)
            % The organization is saved through the person and again as
            % an element of the input; it is written the first time only.
            organization = openminds.core.actors.Organization('fullName', "Test University");
            person = openminds.core.actors.Person('givenName', "Jane", 'familyName', "Doe", ...
                'affiliation', openminds.core.actors.Affiliation('memberOf', organization));

            kgsave({person, organization}, Client=testCase.MockClient, NewInstanceSaveMode="create", Verbose=false);

            testCase.verifyEqual(testCase.MockClient.getCallCount('createNewInstanceWithId'), 2)
            testCase.verifyEqual(testCase.MockClient.getCallCount('updateInstance'), 0)
        end

        function testLogListsEachWriteInOrder(testCase)
            % The organization is written before the person that links to
            % it; the embedded affiliation has no row of its own.
            organization = openminds.core.actors.Organization('fullName', "Test University");
            person = openminds.core.actors.Person('givenName', "Jane", 'familyName', "Doe", ...
                'affiliation', openminds.core.actors.Affiliation('memberOf', organization));

            [ids, log] = kgsave({person, organization}, Client=testCase.MockClient, ...
                Space="some-space", NewInstanceSaveMode="create", Verbose=false);

            testCase.verifyEqual(log.Properties.VariableNames, ...
                {'Action', 'Type', 'Name', 'Identifier', 'Space', 'Matched', 'Payload'})
            testCase.verifyEqual(log.Action, ["create"; "create"])
            testCase.verifyEqual(log.Type, ["Organization"; "Person"])
            testCase.verifyEqual(log.Identifier, [ids(2); ids(1)])
            testCase.verifyEqual(log.Space, ["some-space"; "some-space"])
            testCase.verifyEqual(log.Matched, [false; false])
        end

        function testLogOfAnUpdate(testCase)
            person = openminds.core.actors.Person('givenName', "Jane", 'familyName', "Doe");
            kgsave(person, Client=testCase.MockClient, NewInstanceSaveMode="create", Verbose=false);
            person.givenName = "Janet";

            [~, log] = kgsave(person, Client=testCase.MockClient, Verbose=false);

            testCase.verifyEqual(log.Action, "update")
            testCase.verifyEqual(log.Identifier, string(person.id))
            testCase.verifyEqual(log.Space, "")
        end

        function testEmptyInputGivesAnEmptyLog(testCase)
            [ids, log] = kgsave(openminds.core.actors.Person.empty, Client=testCase.MockClient);

            testCase.verifyEmpty(ids)
            testCase.verifyEqual(height(log), 0)
            testCase.verifyEqual(log.Properties.VariableNames, ...
                {'Action', 'Type', 'Name', 'Identifier', 'Space', 'Matched', 'Payload'})
        end

        function testLogHoldsThePayloadSent(testCase)
            person = openminds.core.actors.Person('givenName', "Jane", 'familyName', "Doe");

            [~, log] = kgsave(person, Client=testCase.MockClient, NewInstanceSaveMode="create", Verbose=false);

            createCall = testCase.MockClient.getLastCallFor('createNewInstanceWithId');
            testCase.verifyEqual(log.Payload, string(createCall.args{2}))
        end

        function testDryRunWritesNothing(testCase)
            organization = openminds.core.actors.Organization('fullName', "Test University");
            person = openminds.core.actors.Person('givenName', "Jane", 'familyName', "Doe", ...
                'affiliation', openminds.core.actors.Affiliation('memberOf', organization));
            originalIds = [string(person.id), string(organization.id)];

            [ids, log] = kgsave(person, Client=testCase.MockClient, NewInstanceSaveMode="create", ...
                Space="some-space", DryRun=true, Verbose=false);

            testCase.verifyEqual(testCase.MockClient.getCallCount('createNewInstanceWithId'), 0)
            testCase.verifyEqual(testCase.MockClient.getCallCount('updateInstance'), 0)
            testCase.verifyEqual([string(person.id), string(organization.id)], originalIds, ...
                'A dry run must not give the instances new identifiers')
            testCase.verifyEqual(ids, originalIds(1))
            testCase.verifyEqual(log.Action, ["create"; "create"])
            testCase.verifyEqual(log.Type, ["Organization"; "Person"])
            testCase.verifyEqual(log.Space, ["some-space"; "some-space"])
            expectedIris = omkg.internal.constants.KgInstanceIRIPrefix + "/" + ...
                extractAfter([originalIds(2); originalIds(1)], "_:");
            testCase.verifyEqual(log.Identifier, expectedIris)
            payload = jsondecode(log.Payload(2));
            testCase.verifyEqual(string(payload.(testCase.PropertyPrefix + "givenName")), "Jane")
        end

        function testDryRunOfAnUpdateSendsNothing(testCase)
            person = openminds.core.actors.Person('givenName', "Jane", 'familyName', "Doe");
            kgsave(person, Client=testCase.MockClient, NewInstanceSaveMode="create", Verbose=false);
            person.givenName = "Janet";

            [~, log] = kgsave(person, Client=testCase.MockClient, DryRun=true, Verbose=false);

            testCase.verifyEqual(testCase.MockClient.getCallCount('updateInstance'), 0)
            testCase.verifyEqual(log.Action, "update")
            testCase.verifyEqual(log.Identifier, string(person.id))
            payload = jsondecode(log.Payload);
            testCase.verifyEqual(string(payload.(testCase.PropertyPrefix + "givenName")), "Janet")
        end

        function testNewInstanceKeepsTheUuidOfItsBlankNodeIdentifier(testCase)
            % The KG UUID of a new instance is the UUID of its blank node
            % identifier, so a repeated create asks for the same UUID.
            person = openminds.core.actors.Person('givenName', "Jane", 'familyName', "Doe");
            blankUuid = extractAfter(string(person.id), "_:");

            id = kgsave(person, Client=testCase.MockClient, NewInstanceSaveMode="create", Verbose=false);

            createCall = testCase.MockClient.getLastCallFor('createNewInstanceWithId');
            testCase.verifyEqual(string(createCall.args{1}), blankUuid)
            testCase.verifyEqual(id, omkg.internal.constants.KgInstanceIRIPrefix + "/" + blankUuid)
        end

        function testSharedLinkIsWrittenOnce(testCase)
            organization = openminds.core.actors.Organization('fullName', "Test University");
            people = [ ...
                openminds.core.actors.Person('givenName', "Jane", 'familyName', "Doe", ...
                    'affiliation', openminds.core.actors.Affiliation('memberOf', organization)), ...
                openminds.core.actors.Person('givenName', "John", 'familyName', "Roe", ...
                    'affiliation', openminds.core.actors.Affiliation('memberOf', organization))];

            kgsave(people, Client=testCase.MockClient, NewInstanceSaveMode="create", Verbose=false);

            testCase.verifyEqual(testCase.MockClient.getCallCount('createNewInstanceWithId'), 3)
            testCase.verifyEqual(testCase.MockClient.getCallCount('updateInstance'), 0)
        end
    end

    methods (Access = private)
        function save(testCase, instance)
            kgsave(instance, Client=testCase.MockClient, NewInstanceSaveMode="create", Verbose=false);
        end

        function payload = lastCreatedPayload(testCase)
            call = testCase.MockClient.getLastCallFor('createNewInstanceWithId');
            payload = jsondecode(call.args{2});
        end

        function state = createSubjectState(testCase)
            age = openminds.core.miscellaneous.QuantitativeValue('value', 12, ...
                'unit', openminds.instanceFromIRI(testCase.LibraryPrefix + "unitOfMeasurement/week"));
            state = openminds.core.research.SubjectState( ...
                'ageCategory', openminds.instanceFromIRI(testCase.LibraryPrefix + "ageCategory/adult"), ...
                'age', age);
        end
    end
end
