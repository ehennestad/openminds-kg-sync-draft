classdef KgRecordingReplayTest < matlab.unittest.TestCase
% KgRecordingReplayTest - Read a recording of real KG responses with kglist and kgpull
%
%   The recording is a folder of KG API responses (see
%   omkg.test.helper.mock.RecordedKgClient), named by the environment
%   variable OMKG_KG_RECORDING. The tests are skipped when it is not set,
%   as in CI: recordings hold real KG documents and are kept outside this
%   repository.
%
%   Example:
%       setenv("OMKG_KG_RECORDING", "/path/to/recording")
%       runtests("omkg.test.replay.KgRecordingReplayTest")

    properties (Constant)
        EnvironmentVariable = "OMKG_KG_RECORDING"
    end

    properties
        Client omkg.test.helper.mock.RecordedKgClient
    end

    methods (TestClassSetup)
        function loadRecording(testCase)
            recordingFolder = string(getenv(testCase.EnvironmentVariable));
            testCase.assumeTrue(recordingFolder ~= "" && isfolder(recordingFolder), ...
                sprintf("Set %s to the folder of a KG recording to run these tests.", ...
                testCase.EnvironmentVariable))

            testCase.applyFixture(omkg.test.fixtures.KgOpenMindsVersionFixture());
            testCase.Client = omkg.test.helper.mock.RecordedKgClient(recordingFolder);
        end
    end

    methods (TestMethodSetup)
        function useEmptyLibraryCache(testCase)
            % Library instances are then read from the recording only, not
            % from the cache of the user running the tests.
            import matlab.unittest.fixtures.TemporaryFolderFixture
            tempFolder = testCase.applyFixture(TemporaryFolderFixture);
            omkg.internal.ControlledInstanceCache.instance('Reset', true, ...
                'File', fullfile(tempFolder.Folder, "cache.json"));
            testCase.addTeardown(@() ...
                omkg.internal.ControlledInstanceCache.instance('Reset', true));
        end
    end

    methods (Test)
        function testKglistReadsEveryRecordedNode(testCase)
            results = omkg.test.helper.listRecordedTypes(testCase.Client);

            unread = vertcat(results.Unread{:});
            testCase.log(1, sprintf("kglist read %d of %d recorded nodes, of %d types, in %.1f s", ...
                sum(results.NumRead), sum(results.NumRecorded), height(results), sum(results.Seconds)))
            testCase.verifyEmpty(unread, ...
                sprintf("kglist did not read %d of the recorded nodes:\n%s", ...
                height(unread), formatUnread(unread)))
        end

        function testKgpullReadsEveryRecordedNode(testCase)
            recordedIds = testCase.Client.listNodeIdentifiers();

            backtraceState = warning('off', 'backtrace');
            testCase.addTeardown(@() warning(backtraceState));
            client = testCase.Client;
            instances = {};
            % The warnings of kgpull name the nodes it could not read;
            % evalc keeps them out of the test log.
            warningText = string(evalc('instances = kgpull(recordedIds, Client=client);'));

            if ~iscell(instances)
                instances = num2cell(instances);
            end
            readIds = string(cellfun(@(instance) instance.id, instances, 'UniformOutput', false));
            missingIds = setdiff(recordedIds, readIds);
            testCase.log(1, sprintf("kgpull read %d of %d recorded nodes", ...
                numel(recordedIds) - numel(missingIds), numel(recordedIds)))
            testCase.verifyEmpty(missingIds, ...
                sprintf("kgpull did not read %d of the recorded nodes. Its warnings:\n%s", ...
                numel(missingIds), warningText))
        end
    end
end

function text = formatUnread(unread)
    lines = "  " + unread.Identifier + ": " + unread.Reason;
    text = strjoin(lines, newline);
end
