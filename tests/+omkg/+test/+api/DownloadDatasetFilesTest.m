classdef DownloadDatasetFilesTest < matlab.unittest.TestCase
% DownloadDatasetFilesTest - Unit tests for omkg.downloadDatasetFiles
%
%   The KG is served by a RecordedKgClient from a recording the test
%   writes, and the data-proxy by a BucketsStubClient that lists objects
%   without sending requests. Downloads are tested with DryRun=true;
%   placeholders are created in a temporary folder.

    properties (Constant)
        KgPrefix = "https://kg.ebrains.eu/api/instances/"
        VersionUUID = "11111111-1111-4111-8111-111111111111"
        OtherVersionUUID = "22222222-2222-4222-8222-222222222222"
        RepositoryUUID = "33333333-3333-4333-8333-333333333333"
        DatasetUUID = "44444444-4444-4444-8444-444444444444"
        SingleVersionDatasetUUID = "55555555-5555-4555-8555-555555555555"
        NoRepositoryVersionUUID = "66666666-6666-4666-8666-666666666666"
        PersonUUID = "77777777-7777-4777-8777-777777777777"
        LicensedVersionUUID = "88888888-8888-4888-8888-888888888888"
        LicenseUUID = "99999999-9999-4999-8999-999999999999"
        UnreadableRepositoryVersionUUID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
        UnreadableRepositoryUUID = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"

        RepositoryIRI = "https://object.cscs.ch/v1/AUTH_63ea6845b1d34ad7a43c8158d9572867/hbp-d000017_Test_pub"
        BucketName = "p63ea6-hbp-d000017_Test_pub"
    end

    properties
        Folder (1,1) string
        KgClient
        BucketClient
    end

    methods (TestClassSetup)
        function setupEnvironment(~)
            omkg.internal.checkEnvironment()
        end
    end

    methods (TestMethodSetup)
        function setupClients(testCase)
            recordingFixture = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            testCase.writeRecording(string(recordingFixture.Folder))
            testCase.KgClient = omkg.test.helper.mock.RecordedKgClient(string(recordingFixture.Folder));

            testCase.BucketClient = omkg.test.helper.mock.BucketsStubClient( ...
                ["README.md", "sub-01/data.nwb"], [10, 2000]);

            folderFixture = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            testCase.Folder = fullfile(string(folderFixture.Folder), "download");

            % createVirtualBucket records each virtual bucket in a list of
            % the user's, kept in this folder
            configFixture = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            previousConfigDir = getenv("EBRAINS_BUCKET_SYNC_CONFIG_DIR");
            setenv("EBRAINS_BUCKET_SYNC_CONFIG_DIR", fullfile(configFixture.Folder, "config"))
            testCase.addTeardown(@setenv, "EBRAINS_BUCKET_SYNC_CONFIG_DIR", previousConfigDir)
        end
    end

    methods (Test)
        function testDryRunListsTheFilesOfTheRepositoryBucket(testCase)
            actions = omkg.downloadDatasetFiles(testCase.VersionUUID, testCase.Folder, DryRun=true, ...
                Client=testCase.KgClient, BucketClient=testCase.BucketClient);

            testCase.verifyEqual(sort(actions.Path), ["README.md"; "sub-01/data.nwb"])
            testCase.verifyEqual(unique(actions.Action), "download")
            testCase.verifyEqual(unique(testCase.BucketClient.ListedBuckets), testCase.BucketName)
            testCase.verifyFalse(isfolder(testCase.Folder))
        end

        function testVirtualCreatesEmptyPlaceholders(testCase)
            omkg.downloadDatasetFiles(testCase.VersionUUID, testCase.Folder, Virtual=true, ...
                Client=testCase.KgClient, BucketClient=testCase.BucketClient);

            placeholder = dir(fullfile(testCase.Folder, "sub-01", "data.nwb"));
            testCase.verifyNumElements(placeholder, 1)
            testCase.verifyEqual(placeholder.bytes, 0)
            testCase.verifyTrue(isfile(fullfile(testCase.Folder, "README.md")))
        end

        function testFilesSelectsTheFilesToDownload(testCase)
            actions = omkg.downloadDatasetFiles(testCase.VersionUUID, testCase.Folder, DryRun=true, ...
                Files="*.nwb", Client=testCase.KgClient, BucketClient=testCase.BucketClient);

            testCase.verifyEqual(actions.Path, "sub-01/data.nwb")
        end

        function testFilesSelectsAFolderOnlyFromTheRootWithALeadingSlash(testCase)
            actions = omkg.downloadDatasetFiles(testCase.VersionUUID, testCase.Folder, DryRun=true, ...
                Files="/sub-01", Client=testCase.KgClient, BucketClient=testCase.BucketClient);
            testCase.verifyEqual(actions.Path, "sub-01/data.nwb")

            actions = omkg.downloadDatasetFiles(testCase.VersionUUID, testCase.Folder, DryRun=true, ...
                Files="/data.nwb", Client=testCase.KgClient, BucketClient=testCase.BucketClient);
            testCase.verifyEmpty(actions.Path, 'A leading "/" should match from the root only')
        end

        function testVirtualTakesEmptyFiles(testCase)
            omkg.downloadDatasetFiles(testCase.VersionUUID, testCase.Folder, Virtual=true, ...
                Files="", Client=testCase.KgClient, BucketClient=testCase.BucketClient);

            testCase.verifyTrue(isfile(fullfile(testCase.Folder, "README.md")))
            testCase.verifyTrue(isfile(fullfile(testCase.Folder, "sub-01", "data.nwb")))
        end

        function testFilesSelectsAFolderFromTheRoot(testCase)
            actions = omkg.downloadDatasetFiles(testCase.VersionUUID, testCase.Folder, DryRun=true, ...
                Files="sub-01/*", Client=testCase.KgClient, BucketClient=testCase.BucketClient);

            testCase.verifyEqual(actions.Path, "sub-01/data.nwb")
        end

        function testFilesSelectsTheFilesToDownloadIntoAVirtualFolder(testCase)
            omkg.downloadDatasetFiles(testCase.VersionUUID, testCase.Folder, Virtual=true, ...
                Client=testCase.KgClient, BucketClient=testCase.BucketClient);

            actions = omkg.downloadDatasetFiles(testCase.VersionUUID, testCase.Folder, DryRun=true, ...
                Files="*.nwb", Client=testCase.KgClient, BucketClient=testCase.BucketClient);

            testCase.verifyEqual(actions.Path, "sub-01/data.nwb")
        end

        function testTakesADatasetVersionInstance(testCase)
            datasetVersion = openminds.core.DatasetVersion(id=testCase.KgPrefix + testCase.VersionUUID);

            actions = omkg.downloadDatasetFiles(datasetVersion, testCase.Folder, DryRun=true, ...
                Client=testCase.KgClient, BucketClient=testCase.BucketClient);

            testCase.verifyEqual(height(actions), 2)
        end

        function testTakesADatasetWithOneVersion(testCase)
            actions = omkg.downloadDatasetFiles(testCase.SingleVersionDatasetUUID, testCase.Folder, DryRun=true, ...
                Client=testCase.KgClient, BucketClient=testCase.BucketClient);

            testCase.verifyEqual(height(actions), 2)
            testCase.verifyEqual(unique(testCase.BucketClient.ListedBuckets), testCase.BucketName)
        end

        function testRefusesADatasetWithSeveralVersionsAndListsThem(testCase)
            try
                omkg.downloadDatasetFiles(testCase.DatasetUUID, testCase.Folder, DryRun=true, ...
                    Client=testCase.KgClient, BucketClient=testCase.BucketClient);
                testCase.verifyFail("omkg.downloadDatasetFiles accepted a dataset with two versions.")
            catch exception
                testCase.verifyEqual(exception.identifier, 'OMKG:downloadDatasetFiles:SeveralVersions')
                testCase.verifySubstring(exception.message, "v1.0  " + testCase.KgPrefix + testCase.VersionUUID)
                testCase.verifySubstring(exception.message, "v2.0  " + testCase.KgPrefix + testCase.OtherVersionUUID)
            end
            testCase.verifyEmpty(testCase.BucketClient.ListedBuckets)
        end

        function testReadsOnlyTheVersionAndItsRepository(testCase)
            omkg.downloadDatasetFiles(testCase.VersionUUID, testCase.Folder, DryRun=true, ...
                Client=testCase.KgClient, BucketClient=testCase.BucketClient);

            requested = erase(testCase.KgClient.RequestedIdentifiers, testCase.KgPrefix);
            testCase.verifyEqual(unique(requested), sort([testCase.VersionUUID, testCase.RepositoryUUID]), ...
                "The author of the version should not be read")
        end

        function testReadsALibraryLinkWithoutCuratorRights(testCase)
            % A user without curator rights is refused GET /instances/{id};
            % the one library link of the version is read in bulk instead.
            testCase.KgClient.RefusesSingleInstanceReads = true;

            actions = omkg.downloadDatasetFiles(testCase.LicensedVersionUUID, testCase.Folder, DryRun=true, ...
                Client=testCase.KgClient, BucketClient=testCase.BucketClient);

            testCase.verifyEqual(height(actions), 2)
            testCase.verifyTrue(ismember(testCase.LicenseUUID, ...
                erase(testCase.KgClient.RequestedIdentifiers, testCase.KgPrefix)), ...
                "The license link should be read")
        end

        function testRefusesAVersionWithoutRepository(testCase)
            testCase.verifyError(@() omkg.downloadDatasetFiles(testCase.NoRepositoryVersionUUID, testCase.Folder, ...
                DryRun=true, Client=testCase.KgClient, BucketClient=testCase.BucketClient), ...
                "OMKG:downloadDatasetFiles:NoRepository")
        end

        function testRefusesAVersionWhoseRepositoryCannotBeRead(testCase)
            % The recording holds no node for the repository the version links to
            testCase.verifyError(@() omkg.downloadDatasetFiles(testCase.UnreadableRepositoryVersionUUID, ...
                testCase.Folder, DryRun=true, Client=testCase.KgClient, ...
                BucketClient=testCase.BucketClient), "OMKG:downloadDatasetFiles:NoRepository")
            testCase.verifyEmpty(testCase.BucketClient.ListedBuckets)
        end

        function testRefusesOtherTypes(testCase)
            testCase.verifyError(@() omkg.downloadDatasetFiles(testCase.PersonUUID, testCase.Folder, ...
                DryRun=true, Client=testCase.KgClient, BucketClient=testCase.BucketClient), ...
                "OMKG:downloadDatasetFiles:UnsupportedType")
        end

        function testRefusesFilesWithVirtual(testCase)
            testCase.verifyError(@() omkg.downloadDatasetFiles(testCase.VersionUUID, testCase.Folder, ...
                Virtual=true, Files="*.nwb", Client=testCase.KgClient, BucketClient=testCase.BucketClient), ...
                "OMKG:downloadDatasetFiles:FilesWithVirtual")
            testCase.verifyFalse(isfolder(testCase.Folder))
        end

        function testRefusesDryRunWithVirtual(testCase)
            testCase.verifyError(@() omkg.downloadDatasetFiles(testCase.VersionUUID, testCase.Folder, ...
                Virtual=true, DryRun=true, Client=testCase.KgClient, BucketClient=testCase.BucketClient), ...
                "OMKG:downloadDatasetFiles:DryRunWithVirtual")
        end
    end

    methods (Access = private)
        function writeRecording(testCase, folder)
            % A recording as RecordedKgClient reads it: one list page per
            % type, with the KG nodes the tests pull
            props = "https://openminds.om-i.org/props/";
            types = "https://openminds.om-i.org/types/";
            kgIri = @(uuid) testCase.KgPrefix + uuid;

            link = @(uuid) containers.Map({'@id'}, {char(kgIri(uuid))});
            node = @(uuid, typeName, names, values) containers.Map( ...
                cellstr(["@id", "@type", props + names]), [{char(kgIri(uuid)), {char(types + typeName)}}, values]);

            version = node(testCase.VersionUUID, "DatasetVersion", ["versionIdentifier", "repository", "author"], ...
                {'v1.0', link(testCase.RepositoryUUID), {link(testCase.PersonUUID)}});
            otherVersion = node(testCase.OtherVersionUUID, "DatasetVersion", ["versionIdentifier", "repository"], ...
                {'v2.0', link(testCase.RepositoryUUID)});
            noRepositoryVersion = node(testCase.NoRepositoryVersionUUID, "DatasetVersion", ...
                "versionIdentifier", {'v0.1'});
            repository = node(testCase.RepositoryUUID, "FileRepository", ["IRI", "name"], ...
                {char(testCase.RepositoryIRI), 'hbp-d000017_Test_pub'});
            dataset = node(testCase.DatasetUUID, "Dataset", ["fullName", "hasVersion"], ...
                {'Test dataset', {link(testCase.VersionUUID), link(testCase.OtherVersionUUID)}});
            singleVersionDataset = node(testCase.SingleVersionDatasetUUID, "Dataset", ["fullName", "hasVersion"], ...
                {'Single version dataset', {link(testCase.VersionUUID)}});
            person = node(testCase.PersonUUID, "Person", ["givenName", "familyName"], {'Jane', 'Doe'});
            licensedVersion = node(testCase.LicensedVersionUUID, "DatasetVersion", ...
                ["versionIdentifier", "repository", "license"], ...
                {'v1.0', link(testCase.RepositoryUUID), link(testCase.LicenseUUID)});
            license = node(testCase.LicenseUUID, "License", ["fullName", "shortName"], ...
                {'Test license', 'TL'});
            unreadableRepositoryVersion = node(testCase.UnreadableRepositoryVersionUUID, ...
                "DatasetVersion", ["versionIdentifier", "repository"], ...
                {'v1.0', link(testCase.UnreadableRepositoryUUID)});

            pages = struct( ...
                "DatasetVersion", {{version, otherVersion, noRepositoryVersion, licensedVersion, unreadableRepositoryVersion}}, ...
                "FileRepository", {{repository}}, ...
                "Dataset", {{dataset, singleVersionDataset}}, ...
                "Person", {{person}}, ...
                "License", {{license}});

            mkdir(fullfile(folder, "bodies"))
            rows = "label,bodyFile";
            for typeName = string(fieldnames(pages))'
                bodyFile = "bodies/" + typeName + ".json";
                writelines(jsonencode(struct("data", {pages.(typeName)})), fullfile(folder, bodyFile))
                rows(end+1) = "instances_" + typeName + "_from0," + bodyFile; %#ok<AGROW>
            end
            writelines(rows, fullfile(folder, "requests.csv"))
        end
    end
end
