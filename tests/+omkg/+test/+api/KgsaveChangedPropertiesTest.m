classdef KgsaveChangedPropertiesTest < matlab.unittest.TestCase
% KgsaveChangedPropertiesTest - kgsave Update sends only what changed since the read
%
%   omkg.internal.ReadValueRecord keeps the values of each KG instance as
%   it was read or last written. kgsave with SaveMode Update sends only
%   the properties whose value differs, and makes no request when none
%   does.

    properties (Constant)
        PersonIri = "https://kg.ebrains.eu/api/instances/e1b2c3d4-0000-4000-8000-000000000001"
        PropertyPrefix = "https___openminds_om_i_org_props_"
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
            import matlab.unittest.fixtures.TemporaryFolderFixture
            testCase.applyFixture(omkg.test.fixtures.PreferencesFixture());
            tempFolder = testCase.applyFixture(TemporaryFolderFixture);
            omkg.internal.ControlledInstanceCache.instance( ...
                'Reset', true, 'File', fullfile(tempFolder.Folder, "cache.json"));
            testCase.addTeardown(@() omkg.internal.ControlledInstanceCache.instance('Reset', true));
            omkg.internal.ReadValueRecord.instance(Reset=true);
            testCase.addTeardown(@() omkg.internal.ReadValueRecord.instance(Reset=true));

            testCase.MockClient = omkg.test.helper.mock.KGIntancesAPIMockClient();
            response = struct('data', struct('x_id', testCase.PersonIri));
            testCase.MockClient.setUpdateResponse(response);
            testCase.MockClient.setReplaceResponse(response);
            testCase.MockClient.setInstanceResponse(testCase.createPersonNode());
        end
    end

    methods (Test)
        function testUnchangedInstanceIsNotSent(testCase)
            person = kgpull(testCase.PersonIri, Client=testCase.MockClient);

            [ids, log] = kgsave(person, Client=testCase.MockClient, Verbose=false);

            testCase.verifyEqual(testCase.MockClient.getCallCount('updateInstance'), 0)
            testCase.verifyEqual(ids, testCase.PersonIri)
            testCase.verifyEqual(log.Action, "unchanged")
            testCase.verifyEqual(log.Payload, "")
        end

        function testOnlyTheChangedPropertyIsSent(testCase)
            person = kgpull(testCase.PersonIri, Client=testCase.MockClient);
            person.givenName = "Janet";

            kgsave(person, Client=testCase.MockClient, Verbose=false);

            payload = testCase.lastPayload('updateInstance');
            testCase.verifyEqual(string(payload.(testCase.PropertyPrefix + "givenName")), "Janet")
            testCase.verifyFalse(isfield(payload, testCase.PropertyPrefix + "familyName"), ...
                'An unchanged property must not be sent')
        end

        function testWithoutARecordEveryPropertyIsSent(testCase)
            % An instance that was not read in this session, for example one
            % loaded from a MAT file, has no record.
            person = openminds.core.actors.Person('givenName', "Jane", 'familyName', "Doe");
            person.id = testCase.PersonIri;

            kgsave(person, Client=testCase.MockClient, Verbose=false);

            payload = testCase.lastPayload('updateInstance');
            testCase.verifyTrue(isfield(payload, testCase.PropertyPrefix + "givenName"))
            testCase.verifyTrue(isfield(payload, testCase.PropertyPrefix + "familyName"))
        end

        function testRecordIsRefreshedAfterASave(testCase)
            person = kgpull(testCase.PersonIri, Client=testCase.MockClient);
            person.givenName = "Janet";
            kgsave(person, Client=testCase.MockClient, Verbose=false);

            [~, log] = kgsave(person, Client=testCase.MockClient, Verbose=false);
            testCase.verifyEqual(log.Action, "unchanged", ...
                'A second save of the same values must send nothing')

            person.familyName = "Smith";
            kgsave(person, Client=testCase.MockClient, Verbose=false);
            payload = testCase.lastPayload('updateInstance');
            testCase.verifyEqual(string(payload.(testCase.PropertyPrefix + "familyName")), "Smith")
            testCase.verifyFalse(isfield(payload, testCase.PropertyPrefix + "givenName"))
            testCase.verifyEqual(testCase.MockClient.getCallCount('updateInstance'), 2)
        end

        function testReplaceSendsTheWholeInstance(testCase)
            person = kgpull(testCase.PersonIri, Client=testCase.MockClient);

            kgsave(person, Client=testCase.MockClient, SaveMode=omkg.enum.SaveMode.Replace, Verbose=false);

            payload = testCase.lastPayload('replaceInstance');
            testCase.verifyTrue(isfield(payload, testCase.PropertyPrefix + "givenName"))
            testCase.verifyTrue(isfield(payload, testCase.PropertyPrefix + "familyName"))
        end

        function testDryRunLeavesTheRecordAsItIs(testCase)
            person = kgpull(testCase.PersonIri, Client=testCase.MockClient);
            person.givenName = "Janet";
            kgsave(person, Client=testCase.MockClient, DryRun=true, Verbose=false);

            [~, log] = kgsave(person, Client=testCase.MockClient, Verbose=false);

            testCase.verifyEqual(log.Action, "update", ...
                'A dry run writes nothing, so the change is still to be sent')
        end
    end

    methods (Access = private)
        function payload = lastPayload(testCase, methodName)
            call = testCase.MockClient.getLastCallFor(methodName);
            testCase.assertNotEmpty(call, sprintf('Expected a call to %s', methodName))
            payload = jsondecode(call.args{2});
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
