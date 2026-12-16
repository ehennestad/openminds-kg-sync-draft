classdef KgsaveReplaceGuardTest < matlab.unittest.TestCase
% KgsaveReplaceGuardTest - kgsave refuses a Replace that would delete values left out on pull
%
%   kgpull leaves out KG values openMINDS cannot hold (empty text, a
%   property the type does not have, text where a link is expected), and
%   omkg.internal.DroppedValueLog records them. Saving such an instance
%   with SaveMode Replace would delete them from the KG, so kgsave raises
%   OMKG:KGMetadataStore:ReplaceWouldDeleteValues before writing anything.

    properties (Constant)
        PersonIri = "https://kg.ebrains.eu/api/instances/c1b2c3d4-0000-4000-8000-000000000001"
        OrganizationIri = "https://kg.ebrains.eu/api/instances/c1b2c3d4-0000-4000-8000-000000000002"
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
            response = struct('data', struct('x_id', testCase.PersonIri));
            testCase.MockClient.setUpdateResponse(response);
            testCase.MockClient.setReplaceResponse(response);
        end
    end

    methods (Test)
        function testReplaceIsRefusedAfterLossyPull(testCase)
            person = testCase.pullPerson(testCase.createLossyPersonNode());

            saveError = testCase.saveAndCatch(person, omkg.enum.SaveMode.Replace);

            testCase.assertNotEmpty(saveError, 'Expected kgsave to refuse the Replace')
            testCase.verifyEqual(saveError.identifier, 'OMKG:KGMetadataStore:ReplaceWouldDeleteValues')
            testCase.verifyEqual(testCase.MockClient.getCallCount('replaceInstance'), 0, ...
                'Nothing may be written when the Replace is refused')
        end

        function testErrorNamesEachValueLeftOut(testCase)
            person = testCase.pullPerson(testCase.createLossyPersonNode());

            saveError = testCase.saveAndCatch(person, omkg.enum.SaveMode.Replace);

            testCase.assertNotEmpty(saveError)
            % Empty text, a property Person does not have, and text where
            % a link is expected
            for path = ["familyName", "nickname", "digitalIdentifier"]
                testCase.verifyTrue(contains(saveError.message, path), ...
                    sprintf('Expected the error to name "%s"', path))
            end
        end

        function testUpdateIsAllowedAfterLossyPull(testCase)
            person = testCase.pullPerson(testCase.createLossyPersonNode());
            person.givenName = "Janet";

            kgsave(person, Client=testCase.MockClient, SaveMode=omkg.enum.SaveMode.Update, Verbose=false);

            testCase.verifyEqual(testCase.MockClient.getCallCount('updateInstance'), 1)
        end

        function testReplaceIsAllowedAfterLosslessPull(testCase)
            person = testCase.pullPerson(testCase.createPersonNode());

            kgsave(person, Client=testCase.MockClient, SaveMode=omkg.enum.SaveMode.Replace, Verbose=false);

            testCase.verifyEqual(testCase.MockClient.getCallCount('replaceInstance'), 1)
        end

        function testLosslessPullClearsEarlierEntry(testCase)
            testCase.pullPerson(testCase.createLossyPersonNode());
            person = testCase.pullPerson(testCase.createPersonNode());

            kgsave(person, Client=testCase.MockClient, SaveMode=omkg.enum.SaveMode.Replace, Verbose=false);

            testCase.verifyEqual(testCase.MockClient.getCallCount('replaceInstance'), 1)
        end

        function testLinkedInstanceIsChecked(testCase)
            % The organization is reached through the embedded affiliation
            % of the person, and Replace applies to it as well.
            omkg.internal.DroppedValueLog.instance().record(testCase.OrganizationIri, "shortName");
            organization = openminds.core.actors.Organization('fullName', "Test University");
            organization.id = testCase.OrganizationIri;
            person = openminds.core.actors.Person('givenName', "Jane", 'familyName', "Doe", ...
                'affiliation', openminds.core.actors.Affiliation('memberOf', organization));
            person.id = testCase.PersonIri;

            saveError = testCase.saveAndCatch(person, omkg.enum.SaveMode.Replace);

            testCase.assertNotEmpty(saveError)
            testCase.verifyEqual(saveError.identifier, 'OMKG:KGMetadataStore:ReplaceWouldDeleteValues')
            testCase.verifyTrue(contains(saveError.message, testCase.OrganizationIri))
            testCase.verifyEqual(testCase.MockClient.getCallCount(), 0)
        end

        function testEmbeddedLinkIsLeftOutOfAnUpdate(testCase)
            % The KG document has a link where openMINDS expects an
            % embedded Affiliation. It is read as a reference of class
            % Affiliation, which holds nothing to write.
            person = testCase.pullPerson(testCase.createPersonNodeWithAffiliationLink());
            testCase.assertTrue(person.affiliation.isReference(), ...
                'Expected the link to be read as an Affiliation reference')
            person.givenName = "Janet";

            testCase.verifyWarning(@() kgsave(person, Client=testCase.MockClient, ...
                SaveMode=omkg.enum.SaveMode.Update, Verbose=false), ...
                'OMKG:kgsave:EmbeddedValueIsLink');

            call = testCase.MockClient.getLastCallFor('updateInstance');
            payload = jsondecode(call.args{2});
            testCase.verifyFalse(isfield(payload, testCase.PropertyPrefix + "affiliation"), ...
                'An update must leave the property out, so that the KG keeps its value')
            testCase.verifyEqual(string(payload.(testCase.PropertyPrefix + "givenName")), "Janet")
        end

        function testReplaceIsRefusedForAnEmbeddedLink(testCase)
            person = openminds.core.actors.Person('givenName', "Jane", 'familyName', "Doe", ...
                'affiliation', openminds.core.actors.Affiliation( ...
                    'id', testCase.OrganizationIri, 'IsReference', true));
            person.id = testCase.PersonIri;

            saveError = testCase.saveAndCatch(person, omkg.enum.SaveMode.Replace);

            testCase.assertNotEmpty(saveError, 'Expected kgsave to refuse the Replace')
            testCase.verifyEqual(saveError.identifier, 'OMKG:KGMetadataStore:ReplaceWouldDeleteValues')
            testCase.verifyTrue(contains(saveError.message, "affiliation"))
            testCase.verifyEqual(testCase.MockClient.getCallCount(), 0)
        end
    end

    methods (Access = private)
        function person = pullPerson(testCase, kgNode)
            testCase.MockClient.setInstanceResponse(kgNode);
            warningState = warning('off', 'all');
            restoreWarnings = onCleanup(@() warning(warningState));
            person = kgpull(testCase.PersonIri, Client=testCase.MockClient);
        end

        function saveError = saveAndCatch(testCase, instance, saveMode)
            % verifyError returns the outputs of the function, not the
            % error, so the error is caught here to read its message.
            try
                kgsave(instance, Client=testCase.MockClient, SaveMode=saveMode, Verbose=false);
                saveError = MException.empty();
            catch saveError
                % Returned to the caller for inspection
            end
        end

        function kgNode = createPersonNode(testCase)
            % A person as the KG API returns it, decoded by jsondecode
            kgNode = struct();
            kgNode.x_id = testCase.PersonIri;
            kgNode.x_type = {'https://openminds.om-i.org/types/Person'};
            kgNode.(testCase.PropertyPrefix + "givenName") = 'Jane';
            kgNode.(testCase.PropertyPrefix + "familyName") = 'Doe';
        end

        function kgNode = createPersonNodeWithAffiliationLink(testCase)
            kgNode = testCase.createPersonNode();
            kgNode.(testCase.PropertyPrefix + "affiliation") = struct('x_id', testCase.OrganizationIri);
        end

        function kgNode = createLossyPersonNode(testCase)
            kgNode = testCase.createPersonNode();
            kgNode.(testCase.PropertyPrefix + "familyName") = '';
            kgNode.(testCase.PropertyPrefix + "nickname") = 'JD';
            kgNode.(testCase.PropertyPrefix + "digitalIdentifier") = 'not a link';
        end
    end
end
