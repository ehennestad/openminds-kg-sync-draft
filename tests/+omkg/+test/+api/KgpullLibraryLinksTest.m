classdef KgpullLibraryLinksTest < matlab.unittest.TestCase
% KgpullLibraryLinksTest - kgpull reads links to library instances as library instances
%
%   A KG node that is an instance of the openMINDS instance library carries
%   its openMINDS IRI in schema.org identifier. kgpull downloads the node
%   behind such a link once, records the IRI, and returns the link as the
%   library instance, with its openMINDS IRI as identifier. The library
%   holds instances of types other than controlled terms, such as licenses;
%   these tests use a license linked from a dataset version.

    properties (Constant)
        DatasetVersionIri = "https://kg.ebrains.eu/api/instances/a1b2c3d4-0000-4000-8000-000000000001"
        LicenseKgIri = "https://kg.ebrains.eu/api/instances/a1b2c3d4-0000-4000-8000-000000000002"
        LicenseOpenMindsIri = "https://openminds.om-i.org/instances/licenses/CC-BY-4.0"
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
        function useEmptyControlledInstanceCache(testCase)
            import matlab.unittest.fixtures.TemporaryFolderFixture
            testCase.applyFixture(omkg.test.fixtures.PreferencesFixture());
            tempFolder = testCase.applyFixture(TemporaryFolderFixture);
            omkg.internal.ControlledInstanceCache.instance( ...
                'Reset', true, 'File', fullfile(tempFolder.Folder, "cache.json"));
            testCase.addTeardown(@() ...
                omkg.internal.ControlledInstanceCache.instance('Reset', true));
        end

        function createMockClient(testCase)
            testCase.MockClient = omkg.test.helper.mock.KGIntancesAPIMockClient();
            testCase.MockClient.setInstanceResponse(testCase.createDatasetVersionKgNode());
            testCase.MockClient.setBulkResponse({testCase.createLicenseKgNode()});
        end
    end

    methods (Test)
        function testLicenseLinkIsReadAsLibraryInstance(testCase)
            datasetVersion = kgpull(testCase.DatasetVersionIri, Client=testCase.MockClient);

            license = datasetVersion.license(1);
            testCase.verifyClass(license, 'openminds.core.data.License')
            testCase.verifyEqual(string(license.id), testCase.LicenseOpenMindsIri)
        end

        function testLicenseNodeIsDownloadedOnce(testCase)
            kgpull(testCase.DatasetVersionIri, Client=testCase.MockClient);
            kgpull(testCase.DatasetVersionIri, Client=testCase.MockClient);

            testCase.verifyEqual(testCase.MockClient.countRequestsFor(testCase.LicenseKgIri), 1, ...
                'The second pull should find the license in the controlled instance cache')
        end

        function testLicenseIsRecordedInCache(testCase)
            kgpull(testCase.DatasetVersionIri, Client=testCase.MockClient);

            cache = omkg.internal.ControlledInstanceCache.instance();
            testCase.verifyTrue(cache.isKnown(testCase.LicenseKgIri))
            testCase.verifyEqual(cache.lookup(testCase.LicenseKgIri), testCase.LicenseOpenMindsIri)
        end

        function testLinkToLicenseRequestedInSameCall(testCase)
            % The license is requested itself, so it is not downloaded as
            % a linked node. The link must read the same as without it.
            testCase.MockClient.setBulkResponse( ...
                {testCase.createDatasetVersionKgNode(), testCase.createLicenseKgNode()});

            instances = kgpull([testCase.DatasetVersionIri, testCase.LicenseKgIri], ...
                Client=testCase.MockClient);

            license = instances{1}.license(1);
            testCase.verifyClass(license, 'openminds.core.data.License')
            testCase.verifyEqual(string(license.id), testCase.LicenseOpenMindsIri)
            testCase.verifyEqual(string(instances{2}.id), testCase.LicenseKgIri, ...
                'The requested license itself should keep its KG IRI')
            testCase.verifyEqual(testCase.MockClient.countBulkCalls(false), 1, ...
                'The license should not be downloaded a second time')
        end

        function testRequestedLicenseIsRecordedInCache(testCase)
            testCase.MockClient.setInstanceResponse(testCase.createLicenseKgNode());

            license = kgpull(testCase.LicenseKgIri, Client=testCase.MockClient);

            testCase.verifyEqual(string(license.id), testCase.LicenseKgIri)
            cache = omkg.internal.ControlledInstanceCache.instance();
            testCase.assertTrue(cache.isKnown(testCase.LicenseKgIri))
            testCase.verifyEqual(cache.lookup(testCase.LicenseKgIri), testCase.LicenseOpenMindsIri)
        end
    end

    methods (Access = private)
        function kgNode = createDatasetVersionKgNode(testCase)
            % A dataset version as the KG API returns it, decoded by jsondecode
            kgNode = struct();
            kgNode.x_id = testCase.DatasetVersionIri;
            kgNode.x_type = {'https://openminds.om-i.org/types/DatasetVersion'};
            kgNode.https___openminds_om_i_org_props_shortName = 'Test dataset';
            kgNode.https___openminds_om_i_org_props_license = struct('x_id', testCase.LicenseKgIri);
        end

        function kgNode = createLicenseKgNode(testCase)
            % A license as the KG API returns it. schema.org identifier
            % holds the KG IRI and the openMINDS IRI of the instance.
            kgNode = struct();
            kgNode.x_id = testCase.LicenseKgIri;
            kgNode.x_type = {'https://openminds.om-i.org/types/License'};
            kgNode.http___schema_org_identifier = {testCase.LicenseKgIri; testCase.LicenseOpenMindsIri};
            kgNode.https___openminds_om_i_org_props_shortName = 'CC-BY-4.0';
            kgNode.https___openminds_om_i_org_props_fullName = 'Creative Commons Attribution 4.0 International';
        end
    end
end
