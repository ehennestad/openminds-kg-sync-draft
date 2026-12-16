classdef KGMetadataStoreTest < matlab.unittest.TestCase
% KGMetadataStoreTest - Load an openminds.Collection from the KG and save it back with omkg.KGMetadataStore
%
%   The store reads through the code of kgpull and writes through the code
%   of kgsave, with the same options. The KG client is the mock
%   KGIntancesAPIMockClient, which answers a create with the full KG IRI
%   of the new instance.

    properties (Constant)
        PersonIri = "https://kg.ebrains.eu/api/instances/d1b2c3d4-0000-4000-8000-000000000001"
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
        function isolate(testCase)
            % Each test starts with no recorded KG values, so an Update
            % sends every property set (see omkg.internal.ReadValueRecord).
            omkg.internal.ReadValueRecord.instance(Reset=true);
            testCase.addTeardown(@() omkg.internal.ReadValueRecord.instance(Reset=true));
            import matlab.unittest.fixtures.TemporaryFolderFixture
            testCase.applyFixture(omkg.test.fixtures.PreferencesFixture());
            tempFolder = testCase.applyFixture(TemporaryFolderFixture);
            omkg.internal.ControlledInstanceCache.instance( ...
                'Reset', true, 'File', fullfile(tempFolder.Folder, "cache.json"));
            testCase.addTeardown(@() omkg.internal.ControlledInstanceCache.instance('Reset', true));
            omkg.internal.DroppedValueLog.instance(Reset=true);
            testCase.addTeardown(@() omkg.internal.DroppedValueLog.instance(Reset=true));

            testCase.MockClient = omkg.test.helper.mock.KGIntancesAPIMockClient();
            testCase.MockClient.setUpdateResponse(struct('data', struct('x_id', testCase.PersonIri)));
        end
    end

    methods (Test)
        function testFromStoreLoadsInstances(testCase)
            testCase.MockClient.setInstanceResponse(testCase.createPersonNode());

            collection = openminds.Collection.fromStore(testCase.createStore());

            testCase.verifyEqual(collection.NumNodes, 1)
            person = collection.get(testCase.PersonIri);
            testCase.verifyClass(person, 'openminds.core.actors.Person')
            testCase.verifyEqual(person.givenName, "Jane")
            testCase.verifyTrue(testCase.MockClient.wasCalledWith('getInstancesBulk', 1, ...
                omkg.internal.util.getIdentifierUUID(testCase.PersonIri)))
        end

        function testEditAndSaveUpdatesTheKgInstance(testCase)
            testCase.MockClient.setInstanceResponse(testCase.createPersonNode());
            collection = openminds.Collection.fromStore(testCase.createStore());

            person = collection.get(testCase.PersonIri);
            person.givenName = "Janet";
            collection.save()

            testCase.verifyEqual(testCase.MockClient.getCallCount('createNewInstanceWithId'), 0)
            testCase.verifyEqual(testCase.MockClient.getCallCount('updateInstance'), 1)
            updateCall = testCase.MockClient.getLastCallFor('updateInstance');
            testCase.verifyEqual(string(updateCall.args{1}), ...
                omkg.internal.util.getIdentifierUUID(testCase.PersonIri))
            payload = jsondecode(updateCall.args{2});
            testCase.verifyEqual(string(payload.(testCase.PropertyPrefix + "givenName")), "Janet")
        end

        function testSaveSkipsLibraryInstances(testCase)
            % A collection holds the library instances its nodes link to
            % as nodes of their own. They are not written.
            state = openminds.core.research.SubjectState( ...
                'ageCategory', openminds.instanceFromIRI(testCase.LibraryPrefix + "ageCategory/adult"));
            subject = openminds.core.research.Subject( ...
                'species', openminds.instanceFromIRI(testCase.LibraryPrefix + "species/musMusculus"), ...
                'studiedState', state);
            store = omkg.KGMetadataStore(Client=testCase.MockClient, NewInstanceSaveMode="create", Verbose=false);
            collection = openminds.Collection(subject, MetadataStore=store);

            collection.save()

            calls = testCase.MockClient.getCallsFor('createNewInstanceWithId');
            createdTypes = arrayfun(@(call) string(jsondecode(call.args{2}).x_type), calls);
            testCase.verifyEqual(sort(createdTypes), ...
                sort(["https://openminds.om-i.org/types/Subject", ...
                "https://openminds.om-i.org/types/SubjectState"]))
            testCase.verifyEqual(testCase.MockClient.getCallCount('updateInstance'), 0, ...
                'Each instance must be written once')
        end

        function testLoadWithoutIdentifiersErrors(testCase)
            store = omkg.KGMetadataStore(Client=testCase.MockClient);

            testCase.verifyError(@() store.load(), 'OMKG:KGMetadataStore:NoIdentifiers')
        end

        function testOptionsAreValidatedAsInKgpullAndKgsave(testCase)
            testCase.verifyError(@() omkg.KGMetadataStore(NumLinksToResolve=-1), ...
                'MATLAB:validators:mustBeNonnegative')
            testCase.verifyError(@() kgpull(testCase.PersonIri, NumLinksToResolve=-1), ...
                'MATLAB:validators:mustBeNonnegative')
            testCase.verifyError(@() omkg.KGMetadataStore(NewInstanceSaveMode="always"), ...
                'MATLAB:validators:mustBeMember')
            testCase.verifyError(@() kgsave(openminds.core.actors.Person(), NewInstanceSaveMode="always"), ...
                'MATLAB:validators:mustBeMember')
        end

        function testDefaultsAreThoseOfKgpullAndKgsave(testCase)
            omkg.setpref("DefaultSpace", "test-space")
            omkg.setpref("NewInstanceSaveMode", "create")

            storeOptions = omkg.internal.resolveOptions("omkg.internal.StoreOptions", struct());
            pullOptions = omkg.internal.resolveOptions("omkg.internal.PullOptions", struct());
            saveOptions = omkg.internal.resolveOptions("omkg.internal.SaveOptions", struct());

            for name = ["NumLinksToResolve", "Stage", "Server"]
                testCase.verifyEqual(storeOptions.(name), pullOptions.(name), name)
            end
            for name = ["Space", "SaveMode", "NewInstanceSaveMode", "Verbose", "Server"]
                testCase.verifyEqual(storeOptions.(name), saveOptions.(name), name)
            end
            testCase.verifyEqual(storeOptions.Space, "test-space")
            testCase.verifyEqual(storeOptions.NewInstanceSaveMode, "create")
        end
    end

    methods (Access = private)
        function store = createStore(testCase)
            store = omkg.KGMetadataStore(Identifiers=testCase.PersonIri, ...
                Client=testCase.MockClient, Verbose=false);
        end

        function kgNode = createPersonNode(testCase)
            % A person as the KG API returns it, decoded by jsondecode
            kgNode = struct();
            kgNode.x_id = testCase.PersonIri;
            kgNode.x_type = {'https://openminds.om-i.org/types/Person'};
            kgNode.(testCase.PropertyPrefix + "givenName") = 'Jane';
            kgNode.(testCase.PropertyPrefix + "familyName") = 'Doe';
        end
    end
end
